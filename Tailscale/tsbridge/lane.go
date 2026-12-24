package tsbridge

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"sync/atomic"
	"time"
)

// Lane is a way for datagrams, beside the relays' for connections: the app sends to 127.0.0.1:Port from the one port it named, and what the other device sends back
// comes there. The app seals what it sends; nothing here reads it. Close ends it, and so does a minute in which the app sends nothing.
type Lane struct {
	Port int
	app  *net.UDPConn
	mac  net.Conn
	n    *node
}

const (
	laneIdle = time.Minute
	laneMTU  = 1500
)

func (l Lane) Close() {
	if l.n != nil {
		l.n.untrack(l.app)
		l.n.untrack(l.mac)
	}
}

// Lane opens one to host:port. No answer is waited for: a datagram's own is the only one there is.
func (b *Bridge) Lane(parent context.Context, host string, port, from int, timeout time.Duration) (Lane, error) {
	if host == "" || port < 1 || port > 65535 || from < 1 || from > 65535 {
		return Lane{}, errors.New("bad address")
	}
	ctx, cancel := context.WithTimeout(parent, timeout)
	defer cancel()
	n := b.current()
	if n == nil {
		return Lane{}, errNotRunning
	}
	if err := n.awaitRunning(ctx); err != nil {
		return Lane{}, err
	}
	_, ip, err := n.find(ctx, host)
	if err != nil {
		return Lane{}, err
	}
	mac, err := n.srv.Sys().Dialer.Get().NetstackDialUDP(ctx, netip.AddrPortFrom(ip, uint16(port)))
	if err != nil {
		return Lane{}, err
	}
	app, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		mac.Close()
		return Lane{}, err
	}
	if !n.track(app, mac) {
		return Lane{}, errNotRunning
	}
	l := Lane{Port: app.LocalAddr().(*net.UDPAddr).Port, app: app, mac: mac, n: n}
	mine := netip.AddrPortFrom(netip.AddrFrom4([4]byte{127, 0, 0, 1}), uint16(from))
	var heard atomic.Int64
	heard.Store(time.Now().UnixNano())
	go func() {
		defer l.Close()
		buf := make([]byte, laneMTU)
		for {
			app.SetReadDeadline(time.Now().Add(laneIdle))
			k, who, err := app.ReadFromUDPAddrPort(buf)
			if err != nil {
				return
			}
			// Any app on the phone can send to 127.0.0.1.
			if netip.AddrPortFrom(who.Addr().Unmap(), who.Port()) != mine {
				if time.Since(time.Unix(0, heard.Load())) > laneIdle {
					return
				}
				continue
			}
			heard.Store(time.Now().UnixNano())
			mac.Write(buf[:k]) // one that is lost is lost
		}
	}()
	go func() {
		defer l.Close()
		buf := make([]byte, laneMTU)
		for {
			k, err := mac.Read(buf)
			if err != nil {
				return
			}
			n.heardPeer.Store(time.Now().UnixNano())
			app.WriteToUDPAddrPort(buf[:k], mine)
		}
	}()
	return l, nil
}
