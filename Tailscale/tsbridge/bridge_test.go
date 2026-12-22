package tsbridge

import (
	"bytes"
	"context"
	"io"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// takeSockets does to this process what iOS does to a suspended app: every socket it has is dead afterwards.
func takeSockets(t *testing.T) {
	t.Helper()
	if _, _, e := syscall.Syscall(436, uintptr(os.Getpid()), 2, 0); e != 0 { // pid_shutdown_sockets(self, disconnect all)
		t.Skipf("this Mac does not let a process take its own sockets: %v", e)
	}
}

func wantCode(t *testing.T, what string, err error, code int) {
	t.Helper()
	if err == nil || Code(err) != code {
		t.Fatalf("%s: %v, want code %d", what, err, code)
	}
	t.Logf("%s: %v (%d)", what, err, code)
}

func TestSignInAndDial(t *testing.T) {
	p := newPhone(t)
	s := p.wait("offered a sign-in page", func(s Status) bool { return s.AuthURL != "" })
	if s.HaveKey || s.State != "NeedsLogin" {
		t.Fatalf("before a first sign-in: %+v", s)
	}
	_, err := p.Dial(p.far.Address, 7455, time.Second)
	wantCode(t, "a dial before the sign-in", err, NeedsSignIn)
	s = p.signIn()
	if s.Name != "ship-iphone" || !s.HaveKey {
		t.Fatalf("signed in: %+v", s)
	}
	s = p.wait("told of the Mac", func(s Status) bool { return len(s.Peers) == 1 })
	if m := s.Peers[0]; m.OS != "macOS" || !m.Online || m.Address != p.far.Address || m.Host != "studio" {
		t.Fatalf("the Mac as listed: %+v", m)
	}
	p.works("the first dial")
	c := p.open(s.Peers[0].DNSName)
	if err := p.echo(c); err != nil {
		t.Fatalf("by its tailnet name: %v", err)
	}
	s = p.wait("a path to the Mac known", func(s Status) bool { return s.Peers[0].Direct })
	t.Logf("the path: %+v", s.Peers[0])

	// The way in: this app's one connection, no other.
	r, err := p.Dial(p.far.Address, 7455, 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	stranger, err := net.Dial("tcp4", "127.0.0.1:"+strconv.Itoa(r.Port))
	if err != nil {
		t.Fatal(err)
	}
	stranger.SetReadDeadline(time.Now().Add(2 * time.Second))
	if _, err := stranger.Read(make([]byte, 1)); err == nil || os.IsTimeout(err) {
		t.Fatalf("another app's connection was let in: %v", err)
	}
	mine, err := p.claim(r, p.far.Pin)
	if err != nil {
		t.Fatalf("a stranger used up the app's turn: %v", err)
	}
	if err := p.echo(mine); err != nil {
		t.Fatal(err)
	}
	if c, err := net.DialTimeout("tcp4", "127.0.0.1:"+strconv.Itoa(r.Port), time.Second); err == nil {
		c.Close()
		t.Fatal("the way in stayed open behind the connection")
	}
	if ifs, _ := net.InterfaceAddrs(); len(ifs) > 0 {
		r, err := p.Dial(p.far.Address, 7455, 5*time.Second)
		if err != nil {
			t.Fatal(err)
		}
		for _, a := range ifs {
			ip, _, _ := net.ParseCIDR(a.String())
			if ip == nil || ip.To4() == nil || ip.IsLoopback() {
				continue
			}
			if c, err := net.DialTimeout("tcp4", net.JoinHostPort(ip.String(), strconv.Itoa(r.Port)), time.Second); err == nil {
				c.Close()
				t.Fatal("the way in is open to the network")
			}
		}
		if _, err := p.claim(r, strings.Repeat("0", 64)); err == nil {
			t.Fatal("a wrong pin was taken")
		}
	}

	_, err = p.Dial("100.100.1.1", 7455, 5*time.Second)
	wantCode(t, "an address no device has", err, UnknownPeer)
	_, err = p.Dial(p.far.Address, 7999, 5*time.Second)
	wantCode(t, "a port nothing listens on", err, Refused)

	// The keys are with the app and nowhere in the library's folder.
	if !bytes.Contains(p.keys.read(), []byte("_machinekey")) {
		t.Fatal("the app was given no keys")
	}
	filepath.WalkDir(p.dir, func(path string, d os.DirEntry, err error) error {
		if err == nil && !d.IsDir() {
			b, _ := os.ReadFile(path)
			t.Logf("on disk: %s, %d bytes", d.Name(), len(b))
			if bytes.Contains(b, []byte("privkey:")) || bytes.Contains(b, []byte("PrivateID")) {
				t.Errorf("%s holds a private key", d.Name())
			}
		}
		return nil
	})

	// A stop ends the connection, and the next launch needs no sign-in.
	if !p.Stop(5 * time.Second) {
		t.Error("the stop took over 5 s")
	}
	if _, err := mine.Read(make([]byte, 1)); err == nil {
		t.Fatal("open after the stop")
	}
	was, t0 := s.Address, time.Now()
	p.launch()
	p.works("at once after a launch, while the node still comes up") // no wait for Running: the dial waits
	if s := p.Status(); !running(s) || s.Address != was {
		t.Fatalf("after a relaunch: %+v", s)
	}
	t.Logf("relaunch to an answer: %v", time.Since(t0).Round(time.Millisecond))
}

func TestSignOutForgets(t *testing.T) {
	p := newPhone(t)
	p.signIn()
	if err := p.Logout(); err != nil {
		t.Fatal(err)
	}
	p.Stop(5 * time.Second)
	if k := p.keys.read(); len(k) != 0 {
		t.Fatalf("%d bytes of keys left", len(k))
	}
	p.launch()
	if s := p.wait("offered a sign-in page", func(s Status) bool { return s.AuthURL != "" }); s.HaveKey {
		t.Fatalf("still signed in: %+v", s)
	}
}

// Fetching a code in another app suspends this one: the page the person has open must still work when they are back.
func TestSignInSurvivesTheBackground(t *testing.T) {
	p := newPhone(t)
	s := p.wait("offered a sign-in page", func(s Status) bool { return s.AuthURL != "" })
	page := s.AuthURL
	takeSockets(t)
	time.Sleep(500 * time.Millisecond)
	if p.Resume("", 300*time.Millisecond) {
		t.Fatal("the node that offered the page was replaced")
	}
	if p.admin("/signin", url.Values{"u": {page}}) != "true" {
		t.Fatal("the page did not take the sign-in")
	}
	p.wait("running", running)
	p.works("signed in across the background")
}

func TestResume(t *testing.T) {
	p := newPhone(t)
	p.signIn()
	c := p.open(p.far.Address)
	fresh := 0
	for i := range 12 {
		takeSockets(t)
		time.Sleep(200 * time.Millisecond)
		if i == 0 {
			if err := p.echo(c); err == nil {
				t.Fatal("the open connection outlived its sockets")
			}
		}
		t0 := time.Now()
		done := make(chan bool, 1)
		go func() { done <- p.Resume("", 2*time.Second) }()
		p.works("back from the background") // beside the look at the node, as the app does
		if <-done {
			fresh++
		}
		t.Logf("cycle %d: the look took %v", i, time.Since(t0).Round(time.Millisecond))
	}
	t.Logf("replaced in %d of 12 returns", fresh)
	if fresh > 0 {
		t.Error("a node that hears again was replaced")
	}
}

func TestDeafNodeIsReplaced(t *testing.T) {
	p := newPhone(t)
	was := p.signIn().Address
	p.works("before")
	old := p.current()
	old.hears(time.Now(), 3*time.Second)  // it heard UDP once
	old.srv.Sys().MagicSock.Get().Close() // deaf for good, as in tailscale#21353
	type res struct {
		r   Relay
		err error
	}
	early := make(chan res, 1)
	go func() { r, err := p.Dial(p.far.Address, 7455, 10*time.Second); early <- res{r, err} }()
	t0 := time.Now()
	if !p.Resume("", 2*time.Second) {
		t.Fatal("a deaf node was kept")
	}
	t.Logf("replaced after %v", time.Since(t0).Round(time.Millisecond))
	got := <-early
	if got.err != nil {
		t.Fatalf("a dial begun on the deaf node did not go on with the fresh one: %v", got.err)
	}
	t.Logf("a dial begun on the deaf node was answered after %v", time.Since(t0).Round(time.Millisecond))
	p.works("on the fresh one")
	if s := p.wait("running", running); s.Address != was {
		t.Fatalf("another device now: %s, was %s", s.Address, was)
	}
	if _, err := old.view.ReadState("x"); err == nil || old.view.WriteState("x", []byte("y")) != nil || bytes.Contains(p.keys.read(), []byte(`"x"`)) {
		t.Fatal("the old node still writes")
	}
	p.Stop(5 * time.Second)
	p.launch()
	p.wait("running", running)
}

func TestApprovalAndExpiry(t *testing.T) {
	p := newPhone(t)
	p.admin("/approval", on(true))
	s := p.wait("offered a sign-in page", func(s Status) bool { return s.AuthURL != "" })
	p.admin("/signin", url.Values{"u": {s.AuthURL}})
	p.wait("waiting for approval", func(s Status) bool { return s.State == "NeedsMachineAuth" })
	_, err := p.Dial(p.far.Address, 7455, 2*time.Second)
	wantCode(t, "a dial before the approval", err, NeedsApproval)
	if p.Resume("", 200*time.Millisecond) {
		t.Error("replaced while waiting for approval")
	}
	p.admin("/approve", nil)
	p.wait("running", running)
	p.works("approved, with no restart")

	p.admin("/expire", on(true))
	s = p.wait("signed out by the clock", func(s Status) bool { return s.State == "NeedsLogin" })
	if !s.HaveKey {
		t.Fatalf("a key that ran out reads as a first sign-in: %+v", s)
	}
	_, err = p.Dial(p.far.Address, 7455, time.Second)
	wantCode(t, "a dial with a key that ran out", err, NeedsSignIn)
	if err := p.Login(); err != nil {
		t.Fatal(err)
	}
	s = p.wait("offered a page again", func(s Status) bool { return s.AuthURL != "" })
	p.admin("/signin", url.Values{"u": {s.AuthURL}})
	time.Sleep(300 * time.Millisecond)
	p.admin("/expire", on(false)) // the new key's own date, which the test server copies from the old one's
	p.wait("running", running)
	p.works("signed in again")
}

// Apart from the rest: the test server says nothing more by itself to a device it was told to send one thing (AddRawMapResponse).
func TestBlockedByRules(t *testing.T) {
	p := newPhone(t)
	p.signIn()
	p.works("let in")
	p.admin("/block", on(true))
	time.Sleep(300 * time.Millisecond)
	t0 := time.Now()
	_, err := p.Dial(p.far.Address, 7455, 12*time.Second)
	wantCode(t, "the rules let nothing in", err, Blocked)
	t.Logf("known after %v", time.Since(t0).Round(time.Millisecond))
	p.admin("/block", on(false))
	time.Sleep(300 * time.Millisecond)
	p.works("the rules changed back")
}

func TestDeadMac(t *testing.T) {
	p := newPhone(t)
	p.signIn()
	c := p.open(p.far.Address)
	if err := p.echo(c); err != nil {
		t.Fatal(err)
	}
	time.Sleep(14 * time.Second) // longer than the watch allows a silent Mac
	if err := p.echo(c); err != nil {
		t.Fatalf("a quiet connection was ended: %v", err)
	}
	p.admin("/offline", on(true))
	p.wait("told the Mac is offline", func(s Status) bool { return len(s.Peers) == 1 && !s.Peers[0].Online })
	p.mac.Process.Signal(syscall.SIGSTOP)
	t0 := time.Now()
	_, err := p.Dial(p.far.Address, 7455, 10*time.Second)
	wantCode(t, "a Mac that is offline", err, Offline)
	t.Logf("known after %v", time.Since(t0).Round(time.Millisecond))
	c.SetReadDeadline(time.Now().Add(30 * time.Second))
	_, err = io.ReadFull(c, make([]byte, 1))
	if os.IsTimeout(err) {
		t.Fatal("a dead Mac was never noticed")
	}
	t.Logf("the open connection ended %v after the Mac froze", time.Since(t0).Round(100*time.Millisecond))
	p.mac.Process.Signal(syscall.SIGCONT)
}

func TestStore(t *testing.T) {
	k := &keychain{}
	s := openStore([]byte("not a state"), k.save)
	v := s.view()
	if err := v.WriteState("a", []byte("1")); err != nil {
		t.Fatal(err)
	}
	k.fails = true
	if err := v.WriteState("a", []byte("2")); err == nil {
		t.Fatal("a write the app could not keep counted")
	}
	if b, _ := v.ReadState("a"); string(b) != "1" {
		t.Fatalf("read %q: a key the next launch would not find is in use", b)
	}
	k.fails = false
	again := openStore(k.read(), k.save).view()
	if b, err := again.ReadState("a"); err != nil || string(b) != "1" {
		t.Fatal("not read back")
	}
	if again.WriteState("a", nil) != nil || again.store.kept["a"] != nil {
		t.Fatal("nil bytes do not delete")
	}
}

// A dial nobody wants any more ends at once and leaves nothing open: the Mac's door has two places for one device, and an abandoned connection would hold one.
func TestCalledOff(t *testing.T) {
	p := newPhone(t)
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { _, err := p.DialContext(ctx, p.far.Address, 7455, 10*time.Second); done <- err }() // no node on the tailnet yet: it waits
	time.Sleep(200 * time.Millisecond)
	cancel()
	select {
	case err := <-done:
		if err == nil {
			t.Fatal("a dial that was called off went through")
		}
	case <-time.After(time.Second):
		t.Fatal("a dial that was called off went on")
	}

	p.signIn()
	open := func() int { n := p.current(); n.mu.Lock(); defer n.mu.Unlock(); return len(n.open) }
	r, err := p.Dial(p.far.Address, 7455, 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	if open() == 0 {
		t.Fatal("nothing open behind a way in")
	}
	r.Drop()
	for end := time.Now().Add(time.Second); open() > 0; time.Sleep(10 * time.Millisecond) {
		if time.Now().After(end) {
			t.Fatal("the connection to the Mac stayed open")
		}
	}
	if c, err := net.DialTimeout("tcp4", "127.0.0.1:"+strconv.Itoa(r.Port), time.Second); err == nil {
		c.Close()
		t.Fatal("the way in stayed open")
	}
	r.Drop()

	// Once the app is through, Drop is nothing to it.
	r, err = p.Dial(p.far.Address, 7455, 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	c, err := p.claim(r, p.far.Pin)
	if err != nil {
		t.Fatal(err)
	}
	r.Drop()
	if err := p.echo(c); err != nil {
		t.Fatalf("a session in use was dropped: %v", err)
	}
}
