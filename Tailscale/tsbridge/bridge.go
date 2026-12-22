// Package tsbridge puts one device on a tailnet from inside an app: Tailscale's library (tsnet, WireGuard and a TCP stack in the process), with no VPN and no Network
// Extension. It hands out 127.0.0.1 ports, each good for one connection, that lead to one port of one device of the tailnet. The C surface is in ../bridge; everything
// that decides anything is here, where ../e2e tests it.
package tsbridge

import (
	"context"
	"errors"
	"net"
	"os"
	"strings"
	"sync"
	"time"

	"tailscale.com/ipn"
	"tailscale.com/ipn/ipnstate"
	"tailscale.com/net/netmon"
	"tailscale.com/tailcfg"
)

type Config struct {
	// StateDir is for the library's own files. No key is in them (store).
	StateDir string
	// Hostname is this device's name on the tailnet.
	Hostname string
	// ControlURL is "" for Tailscale's own; the tests' is on this machine.
	ControlURL string
	// State is what Save last got, nil for a device that never signed in.
	State []byte
	// Save keeps the state, keys included, before the library goes on; nil bytes: forget it.
	Save func([]byte) error
	// Interface is the network interface the phone uses now, "" when unknown.
	Interface string
	Logf      func(string, ...any)
}

// Status is all the app reads, in one look.
type Status struct {
	// State is ipn's name for it: NoState NeedsLogin NeedsMachineAuth Stopped Starting Running.
	State string `json:"state"`
	// AuthURL is Tailscale's sign-in page, while a sign-in waits.
	AuthURL string `json:"authURL,omitempty"`
	// HaveKey: this device was signed in before, so NeedsLogin means that its key ran out or its entry was removed.
	HaveKey bool   `json:"haveKey"`
	Name    string `json:"name,omitempty"`
	Address string `json:"address,omitempty"`
	Peers   []Peer `json:"peers,omitempty"`
	Error   string `json:"error,omitempty"`
}

// Peer is another device of the tailnet, and how packets reach it now.
type Peer struct {
	Host    string `json:"host,omitempty"` // as the device calls itself
	DNSName string `json:"dnsName,omitempty"`
	OS      string `json:"os,omitempty"`
	Address string `json:"address"`
	Online  bool   `json:"online"`
	Active  bool   `json:"active"`          // packets went either way in the last minutes: only then do the next three say anything
	Direct  bool   `json:"direct"`          // straight to it
	Peer    bool   `json:"peerRelay"`       // through another device of the tailnet
	Relay   string `json:"relay,omitempty"` // the place of Tailscale's own relay it would use
}

// Why a dial failed, as TailnetLibrary.DialFailure reads it. Never renumbered on one side alone.
const (
	NotRunning    = -1
	UnknownPeer   = -2 // no such device in this tailnet, or the rules hide it
	Refused       = -3 // the device answered: nothing listens on that port
	TimedOut      = -4
	Other         = -5
	Offline       = -6
	Blocked       = -7
	NeedsSignIn   = -8
	NeedsApproval = -9
)

func Code(err error) int {
	switch {
	case errors.Is(err, errNeedsSignIn):
		return NeedsSignIn
	case errors.Is(err, errNeedsApproval):
		return NeedsApproval
	case errors.Is(err, errOffline):
		return Offline
	case errors.Is(err, errBlocked):
		return Blocked
	case errors.Is(err, errNotRunning), errors.Is(err, net.ErrClosed):
		return NotRunning
	case errors.Is(err, errUnknownPeer):
		return UnknownPeer
	case errors.Is(err, context.DeadlineExceeded), errors.Is(err, os.ErrDeadlineExceeded), strings.Contains(err.Error(), "timed out"):
		return TimedOut
	case strings.Contains(err.Error(), "refused"): // the tailnet stack gives its own text, no errno
		return Refused
	}
	return Other
}

// Bridge is this device's place on the tailnet, whichever node carries it now.
type Bridge struct {
	cfg   Config
	store *store

	resuming sync.Mutex // one return to the foreground at a time

	mu   sync.Mutex
	node *node  // nil once stopped
	last string // the interface last named
}

func Start(c Config) (*Bridge, error) {
	if c.StateDir == "" || c.Hostname == "" || c.Save == nil {
		return nil, errors.New("a state folder, a host name and a way to save are required")
	}
	b := &Bridge{cfg: c, store: openStore(c.State, c.Save), last: c.Interface}
	c.State = nil
	b.cfg.State = nil
	n, err := b.fresh()
	if err != nil {
		return nil, err
	}
	b.node = n
	return b, nil
}

func (b *Bridge) fresh() (*node, error) {
	b.mu.Lock()
	netmon.UpdateLastKnownDefaultRouteInterface(b.last)
	b.mu.Unlock()
	view := b.store.view()
	n, err := startNode(b.cfg, view)
	if err != nil {
		view.setRetired(true)
		return nil, err
	}
	return n, nil
}

func (b *Bridge) current() *node {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.node
}

func (b *Bridge) Status() Status {
	n := b.current()
	if n == nil {
		return Status{State: ipn.Stopped.String()}
	}
	st, err := n.status(true)
	if err != nil {
		return Status{State: ipn.NoState.String(), Error: err.Error()}
	}
	out := Status{State: st.BackendState, AuthURL: st.AuthURL, HaveKey: st.HaveNodeKey}
	if st.Self != nil {
		out.Name = firstLabel(st.Self.DNSName)
		if out.Name == "" {
			out.Name = st.Self.HostName
		}
	}
	for _, ip := range st.TailscaleIPs {
		if ip.Is4() {
			out.Address = ip.String()
		}
	}
	places := regions(n)
	for _, p := range st.Peer {
		q := Peer{Host: p.HostName, DNSName: strings.TrimSuffix(p.DNSName, "."), OS: p.OS, Online: p.Online, Active: p.Active,
			Direct: p.CurAddr != "", Peer: p.CurAddr == "" && p.PeerRelay != "", Relay: placeOf(p, places)}
		for _, ip := range p.TailscaleIPs {
			if ip.Is4() {
				q.Address = ip.String()
			}
		}
		if q.Address != "" {
			out.Peers = append(out.Peers, q)
		}
	}
	return out
}

func firstLabel(dns string) string { s, _, _ := strings.Cut(dns, "."); return s }

func placeOf(p *ipnstate.PeerStatus, places map[tailcfg.DERPRegionID]*tailcfg.DERPRegion) string {
	for _, r := range places {
		if r.RegionCode == p.Relay {
			return r.RegionName
		}
	}
	return p.Relay
}

// regions is Tailscale's list of its relays, by number.
func regions(n *node) map[tailcfg.DERPRegionID]*tailcfg.DERPRegion {
	ctx, cancel := context.WithTimeout(n.gone, 2*time.Second)
	defer cancel()
	m, err := n.lc.CurrentDERPMap(ctx)
	if err != nil || m == nil {
		return nil
	}
	return m.Regions
}

// Login asks Tailscale for a new sign-in page (Status.AuthURL), after a key ran out: the library asks by itself only at its start.
func (b *Bridge) Login() error {
	n := b.current()
	if n == nil {
		return errNotRunning
	}
	ctx, cancel := context.WithTimeout(n.gone, 10*time.Second)
	defer cancel()
	return n.lc.StartLoginInteractive(ctx)
}

// Dial connects to host:port on the tailnet first, and only then opens the way in. So "the Mac did not answer" is an error here, not a TLS handshake that hangs behind a
// loopback connection already accepted. It waits for a node still coming up, and goes on with the fresh one when a deaf one is replaced under it.
func (b *Bridge) Dial(host string, port int, timeout time.Duration) (Relay, error) {
	return b.DialContext(context.Background(), host, port, timeout)
}

// DialContext is Dial for a caller that may no longer want it: once ctx is done it ends at once, and leaves nothing open.
func (b *Bridge) DialContext(parent context.Context, host string, port int, timeout time.Duration) (Relay, error) {
	if host == "" || port < 1 || port > 65535 {
		return Relay{}, errors.New("bad address")
	}
	ctx, cancel := context.WithTimeout(parent, timeout)
	defer cancel()
	for {
		n := b.current()
		if n == nil {
			return Relay{}, errNotRunning
		}
		c, err := n.connect(ctx, host, port)
		if err == nil {
			var r Relay
			if r, err = n.relay(c); err == nil {
				if err = parent.Err(); err == nil {
					return r, nil
				}
				r.Drop()
			}
		}
		if ctx.Err() != nil || b.current() == n {
			return Relay{}, err
		}
	}
}

// NetworkChanged is for each change of the phone's network. The interface is remembered for the nodes to come.
func (b *Bridge) NetworkChanged(ifName string) {
	b.mu.Lock()
	if ifName != "" {
		b.last = ifName
	}
	n := b.node
	b.mu.Unlock()
	if n != nil {
		n.networkChanged(ifName)
	}
}

// Resume is the return to the foreground: the sockets are bound again, and a node that then hears nothing for `silence` is replaced by a fresh one on the same state, which is
// the only thing that helped people whose node iOS left deaf (tailscale#21353). The old one closes in the background. True when it was replaced.
//
// Never while a sign-in waits: the page the person has open belongs to the node that asked for it.
func (b *Bridge) Resume(ifName string, silence time.Duration) bool {
	b.resuming.Lock()
	defer b.resuming.Unlock()
	since := time.Now()
	old := b.current()
	if old == nil {
		return false
	}
	// Beside this, with a limit: a node that hangs over its own sockets is as deaf as one that hears nothing.
	heard := make(chan bool, 1)
	go func() {
		b.NetworkChanged(ifName)
		heard <- old.hears(since, silence)
	}()
	st, err := old.status(false)
	if err == nil && (!st.HaveNodeKey || st.BackendState == ipn.NeedsLogin.String() || st.BackendState == ipn.NeedsMachineAuth.String()) {
		return false
	}
	select {
	case ok := <-heard:
		if ok {
			return false
		}
	case <-time.After(silence + 3*time.Second):
	}
	// From here on only the fresh one writes. The old one goes on carrying dials until the fresh one stands.
	old.view.setRetired(true)
	n, err := b.fresh()
	if err != nil {
		old.view.setRetired(false)
		return false
	}
	b.mu.Lock()
	stopped := b.node != old // meanwhile
	if !stopped {
		b.node = n
	}
	b.mu.Unlock()
	if stopped {
		old = n
	}
	go old.stop()
	return !stopped
}

// Logout tells Tailscale that this device is gone, as far as it can be told, then forgets the keys either way.
func (b *Bridge) Logout() error {
	b.resuming.Lock()
	defer b.resuming.Unlock()
	n := b.current()
	if n == nil {
		return b.store.clear()
	}
	ctx, cancel := context.WithTimeout(n.gone, 8*time.Second)
	defer cancel()
	err := n.lc.Logout(ctx)
	n.view.setRetired(true)
	return errors.Join(err, b.store.clear())
}

// Stop ends every connection at once and waits up to limit for the rest. False when that took longer: it goes on by itself.
func (b *Bridge) Stop(limit time.Duration) bool {
	b.mu.Lock()
	n := b.node
	b.node = nil
	b.mu.Unlock()
	if n == nil {
		return true
	}
	done := make(chan struct{})
	go func() { n.stop(); close(done) }()
	select {
	case <-done:
		return true
	case <-time.After(limit):
		return false
	}
}
