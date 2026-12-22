package tsbridge

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"tailscale.com/client/local"
	"tailscale.com/envknob"
	"tailscale.com/ipn"
	"tailscale.com/ipn/ipnstate"
	"tailscale.com/net/netmon"
	"tailscale.com/tailcfg"
	"tailscale.com/tsnet"
)

// node is one run of Tailscale's library. A Bridge has one at a time, and makes another when iOS left the one it has deaf.
type node struct {
	srv  *tsnet.Server
	lc   *local.Client
	view *storeView

	gone    context.Context // done once stopped: every dial under way ends then
	stopped context.CancelFunc

	heardUDP  atomic.Bool  // a STUN answer came through UDP at some time: this network, or an earlier one, lets UDP through
	heardPeer atomic.Int64 // when a spliced connection last brought bytes, or a dial was answered (unix ns)

	mu     sync.Mutex
	closed bool
	open   map[interface{ Close() error }]struct{} // listeners and spliced connections
}

func startNode(c Config, view *storeView) (*node, error) {
	// Before anything else of the library runs. No upload to log.tailscale.com: the build leaves the uploader out
	// (ts_omit_logtail) and this switch turns off whatever would still ask for it.
	envknob.SetNoLogsNoSupport()
	// No port mapper: it talks to the Wi-Fi's router (NAT-PMP, PCP, UPnP), which makes iOS ask for the local network
	// on any Wi-Fi, even far from the Mac.
	envknob.Setenv("TS_DISABLE_PORTMAPPER", "true")
	// tsnet takes these from the environment when its own fields are empty. Only a person signs this device in.
	for _, k := range []string{"TS_AUTHKEY", "TS_AUTH_KEY", "TS_CLIENT_SECRET", "TS_CLIENT_ID", "TS_ID_TOKEN", "TS_AUDIENCE", "TS_CONTROL_URL"} {
		os.Unsetenv(k)
	}
	logf := c.Logf
	if logf == nil {
		logf = func(string, ...any) {}
	}
	control := c.ControlURL
	if control == "" {
		control = ipn.DefaultControlURL
	}
	s := &tsnet.Server{Dir: c.StateDir, Store: view, Hostname: c.Hostname, ControlURL: control, UserLogf: logf, Logf: logf}
	if err := s.Start(); err != nil {
		s.Close()
		return nil, err
	}
	lc, err := s.LocalClient()
	if err != nil {
		s.Close()
		return nil, err
	}
	// Without this every call first looks for the Tailscale app's own token: on macOS it runs lsof and reads
	// /Library/Tailscale, another app's state, and GOOS=ios compiles the same code.
	lc.OmitAuth = true
	n := &node{srv: s, lc: lc, view: view, open: map[interface{ Close() error }]struct{}{}}
	n.gone, n.stopped = context.WithCancel(context.Background())
	return n, nil
}

func (n *node) status(peers bool) (*ipnstate.Status, error) {
	ctx, cancel := context.WithTimeout(n.gone, 2*time.Second)
	defer cancel()
	if peers {
		return n.lc.Status(ctx)
	}
	return n.lc.StatusWithoutPeers(ctx)
}

// awaitRunning waits for a node that is still coming up (a dial right after the launch, or while a fresh node replaces a deaf one).
func (n *node) awaitRunning(ctx context.Context) error {
	for {
		st, err := n.status(false)
		if err == nil {
			switch st.BackendState {
			case ipn.Running.String():
				return nil
			case ipn.NeedsLogin.String():
				return errNeedsSignIn
			case ipn.NeedsMachineAuth.String():
				return errNeedsApproval
			}
		}
		select {
		case <-ctx.Done():
			return errNotRunning
		case <-time.After(40 * time.Millisecond):
		}
	}
}

// find gives the peer that host names: its address (either family), its full name on the tailnet, or that name's first part. The
// list of peers comes a moment after the node runs, so a stranger is one only after a second of it.
func (n *node) find(ctx context.Context, host string) (*ipnstate.PeerStatus, netip.Addr, error) {
	ip, _ := netip.ParseAddr(host)
	name := strings.ToLower(strings.TrimSuffix(host, "."))
	for end := time.Now().Add(time.Second); ; {
		if st, err := n.status(true); err == nil {
			for _, p := range st.Peer {
				if ip.IsValid() {
					for _, a := range p.TailscaleIPs {
						if a == ip {
							return p, ip, nil
						}
					}
				} else if full := strings.ToLower(strings.TrimSuffix(p.DNSName, ".")); full != "" && (full == name || strings.HasPrefix(full, name+".")) && len(p.TailscaleIPs) > 0 {
					return p, p.TailscaleIPs[0], nil
				}
			}
		}
		if time.Now().After(end) {
			return nil, ip, errUnknownPeer
		}
		select {
		case <-ctx.Done():
			return nil, ip, errUnknownPeer
		case <-time.After(40 * time.Millisecond):
		}
	}
}

const (
	offlineWait = 3 * time.Second // for a peer the tailnet says is offline: it may be a moment behind
	blockedAsk  = 4 * time.Second // an online peer that answers no connection by now is asked whether it is there at all
	blockedWait = 3 * time.Second // and one that is there has this much longer to answer
)

// connect reaches host:port on the tailnet, or says why not.
func (n *node) connect(parent context.Context, host string, port int) (net.Conn, error) {
	ctx, cancel := context.WithCancelCause(parent)
	defer cancel(nil)
	defer context.AfterFunc(n.gone, func() { cancel(errNotRunning) })()
	if err := n.awaitRunning(ctx); err != nil {
		return nil, err
	}
	peer, ip, err := n.find(ctx, host)
	if err != nil {
		return nil, err
	}
	if !peer.Online {
		defer time.AfterFunc(offlineWait, func() { cancel(errOffline) }).Stop()
	} else {
		defer time.AfterFunc(blockedAsk, func() {
			// Tailscale's own ping passes whatever the access rules say, so an answer to it and none to the connection
			// means that something on the way in drops the connection: the tailnet's rules, or a firewall on the Mac.
			if n.ping(ctx, ip) {
				time.AfterFunc(blockedWait, func() { cancel(errBlocked) })
			}
		}).Stop()
	}
	// Straight into the tailnet's own network stack. tsnet's Dial falls back to the system's network for an address that is no peer's; this never does.
	c, err := n.srv.Sys().Dialer.Get().NetstackDialTCP(ctx, netip.AddrPortFrom(ip, uint16(port)))
	if err != nil {
		if why := context.Cause(ctx); why != nil {
			return nil, why
		}
		return nil, err
	}
	n.heardPeer.Store(time.Now().UnixNano())
	return c, nil
}

func (n *node) ping(ctx context.Context, ip netip.Addr) bool {
	ctx, cancel := context.WithTimeout(ctx, 1800*time.Millisecond)
	defer cancel()
	r, err := n.lc.Ping(ctx, ip, tailcfg.PingTSMP)
	return err == nil && r.Err == ""
}

// networkChanged binds the node's sockets again, on the interface the phone now uses ("en0", "pdp_ip0"; "" leaves it as it was).
// iOS takes a suspended app's sockets, so it is also what a return to the foreground needs.
func (n *node) networkChanged(ifName string) {
	netmon.UpdateLastKnownDefaultRouteInterface(ifName)
	n.srv.Sys().NetMon.Get().InjectEvent()
	ms := n.srv.Sys().MagicSock.Get()
	ms.Rebind()
	ms.ReSTUN("app-network-changed")
}

// hears waits up to limit for a sign that the node receives anything since it was rebound at `since`: an answer over UDP, bytes from
// the Mac, or, on a network that never let UDP through, a frame from Tailscale's relay.
func (n *node) hears(since time.Time, limit time.Duration) bool {
	for end := since.Add(limit); ; {
		if r := n.srv.Sys().MagicSock.Get().GetLastNetcheckReport(n.gone); r != nil && r.UDP {
			n.heardUDP.Store(true)
			if r.Now.After(since) {
				return true
			}
		}
		if n.heardPeer.Load() > since.UnixNano() {
			return true
		}
		if !n.heardUDP.Load() {
			if st, err := n.status(false); err == nil && st.Self != nil {
				for id, region := range regions(n) {
					if region.RegionCode == st.Self.Relay && n.srv.Sys().HealthTracker.Get().GetDERPRegionReceivedTime(id).After(since) {
						return true
					}
				}
			}
		}
		if time.Now().After(end) || n.gone.Err() != nil {
			return false
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func (n *node) track(cs ...interface{ Close() error }) bool {
	n.mu.Lock()
	defer n.mu.Unlock()
	for _, c := range cs {
		if n.closed {
			c.Close()
		} else {
			n.open[c] = struct{}{}
		}
	}
	return !n.closed
}

func (n *node) untrack(c interface{ Close() error }) {
	c.Close()
	n.mu.Lock()
	delete(n.open, c)
	n.mu.Unlock()
}

// stop ends every connection at once, then the library, which can take long: a report on Tailscale's tracker saw nine minutes after a stay
// in the background (tailscale#21353). So nobody waits for it but Bridge.Stop, for as long as it is told.
func (n *node) stop() {
	n.view.setRetired(true)
	n.stopped()
	n.mu.Lock()
	n.closed = true
	for c := range n.open {
		c.Close()
	}
	n.mu.Unlock()
	n.srv.Close()
}

var (
	errNotRunning    = errors.New("tailscale is not running")
	errNeedsSignIn   = errors.New("tailscale needs a sign-in")
	errNeedsApproval = errors.New("the tailnet has not approved this device")
	errUnknownPeer   = errors.New("no such device in this tailnet")
	errOffline       = errors.New("the device is offline")
	errBlocked       = errors.New("the device is there and drops the connection")
)
