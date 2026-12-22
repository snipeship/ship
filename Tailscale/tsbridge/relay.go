package tsbridge

import (
	"io"
	"net"
	"net/netip"
	"sync"
	"sync/atomic"
	"time"
)

// Relay is one connection's way in: the app connects from 127.0.0.1:From to 127.0.0.1:Port, once, within five seconds. The bytes are the app's own TLS; nothing here reads them.
type Relay struct {
	Port, From int
	drop       func()
}

// Drop closes a way in that nobody will use, and the connection behind it, so that the Mac does not hold a place for it. After the app has come through it does nothing.
func (r Relay) Drop() {
	if r.drop != nil {
		r.drop()
	}
}

const claimWithin = 5 * time.Second

// relay hands remote to the first connection that comes from the port the app was told to use. Any app on the phone can reach 127.0.0.1, so one that
// tries the open port is turned away, and does not use up the app's turn.
func (n *node) relay(remote net.Conn) (Relay, error) {
	loopback := net.IPv4(127, 0, 0, 1)
	ln, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: loopback})
	if err != nil {
		remote.Close()
		return Relay{}, err
	}
	// A port that is free now, for the app to connect from.
	probe, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: loopback})
	if err != nil {
		ln.Close()
		remote.Close()
		return Relay{}, err
	}
	r := Relay{Port: ln.Addr().(*net.TCPAddr).Port, From: probe.Addr().(*net.TCPAddr).Port}
	probe.Close()
	r.drop = func() { ln.Close() } // the wait below ends with it, and closes remote
	if !n.track(ln, remote) {
		return Relay{}, errNotRunning
	}
	ln.SetDeadline(time.Now().Add(claimWithin))
	go func() {
		for {
			c, err := ln.AcceptTCP()
			if err != nil {
				n.untrack(ln)
				n.untrack(remote)
				return
			}
			if a, ok := c.RemoteAddr().(*net.TCPAddr); !ok || !a.IP.IsLoopback() || a.Port != r.From {
				c.Close()
				continue
			}
			n.untrack(ln)
			if n.track(c) {
				n.splice(c, remote)
			} else {
				n.untrack(remote)
			}
			return
		}
	}()
	return r, nil
}

// splice carries bytes both ways until either side ends, then ends both.
func (n *node) splice(app, mac net.Conn) {
	var wg sync.WaitGroup
	heard := time.Now().UnixNano()
	n.heardPeer.Store(heard)
	done := make(chan struct{})
	s := &spliced{n: n, mac: mac}
	s.heard.Store(heard)
	go s.watch(done)
	one := func(dst, src net.Conn) {
		defer wg.Done()
		r := io.Reader(struct{ io.Reader }{src})
		if src == mac {
			r = s
		}
		_, err := io.CopyBuffer(struct{ io.Writer }{dst}, r, make([]byte, 128<<10))
		if w, ok := dst.(interface{ CloseWrite() error }); ok && err == nil {
			w.CloseWrite() // a clean end goes on as one
			return
		}
		app.Close()
		mac.Close()
	}
	wg.Add(2)
	go one(app, mac)
	go one(mac, app)
	wg.Wait()
	close(done)
	n.untrack(app)
	n.untrack(mac)
}

// watch stands in for the app's own TCP keepalive (RemoteTLS.tcpOptions: 5 s idle, every 2 s, 3 misses): that connection now ends at 127.0.0.1, where nothing is
// ever lost, and the tailnet stack's own keepalive is two hours. A silent Mac is pinged inside the tunnel, and one that stays silent ends both sides.
func (s *spliced) watch(done <-chan struct{}) {
	at, err := netip.ParseAddrPort(s.mac.RemoteAddr().String())
	if err != nil {
		return
	}
	misses := 0
	t := time.NewTicker(2 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-done:
			return
		case <-t.C:
		}
		if time.Since(time.Unix(0, s.heard.Load())) < 5*time.Second || s.n.ping(s.n.gone, at.Addr().Unmap()) {
			misses = 0
		} else if misses++; misses == 3 {
			s.mac.Close()
			return
		}
	}
}

// spliced reads the Mac's side and notes when it last sent anything.
type spliced struct {
	n     *node
	mac   net.Conn
	heard atomic.Int64
}

func (s *spliced) Read(p []byte) (int, error) {
	k, err := s.mac.Read(p)
	if k > 0 {
		now := time.Now().UnixNano()
		s.heard.Store(now)
		s.n.heardPeer.Store(now)
	}
	return k, err
}
