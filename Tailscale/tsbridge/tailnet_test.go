package tsbridge

// A whole tailnet on this machine: Tailscale's own test control server, its relay and STUN on 127.0.0.1, and a stand-in Mac, all in a child process. No real
// tailnet, no login, nothing off this machine.

import (
	"bufio"
	"bytes"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"os/exec"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"tailscale.com/derp/derpserver"
	"tailscale.com/net/netns"
	"tailscale.com/net/stun/stuntest"
	"tailscale.com/tailcfg"
	"tailscale.com/tsnet"
	"tailscale.com/tstest/integration/testcontrol"
	"tailscale.com/types/key"
	"tailscale.com/types/logger"
	"tailscale.com/types/nettype"
)

const alpn = "sill/1"

func TestMain(m *testing.M) {
	// Off for both sides: it ties sockets to the real network interface, and everything here is on 127.0.0.1.
	netns.SetEnabled(false)
	os.Exit(m.Run())
}

func relays(t *testing.T) *tailcfg.DERPMap {
	d := derpserver.New(key.NewNode(), logger.Discard)
	s := httptest.NewUnstartedServer(derpserver.Handler(d))
	s.Config.TLSNextProto = map[string]func(*http.Server, *tls.Conn, http.Handler){}
	s.StartTLS()
	stun, done := stuntest.ServeWithPacketListener(t, nettype.Std{})
	t.Cleanup(func() { s.CloseClientConnections(); s.Close(); d.Close(); done() })
	return &tailcfg.DERPMap{Regions: map[tailcfg.DERPRegionID]*tailcfg.DERPRegion{1: {RegionID: 1, RegionCode: "tst", RegionName: "Test City",
		Nodes: []*tailcfg.DERPNode{{Name: "t1", RegionID: 1, HostName: "127.0.0.1", IPv4: "127.0.0.1", IPv6: "none",
			STUNPort: stun.Port, DERPPort: s.Listener.Addr().(*net.TCPAddr).Port, InsecureForTests: true, STUNTestIP: "127.0.0.1"}}}}}
}

type farSide struct{ Control, Address, Pin, Admin string }

// TestFarSide is the child's part, not a test of its own.
func TestFarSide(t *testing.T) {
	if os.Getenv("SHIP_FAR_SIDE") == "" {
		t.Skip("the child's part")
	}
	control := &testcontrol.Server{DERPMap: relays(t), DNSConfig: &tailcfg.DNSConfig{Proxied: true}, MagicDNSDomain: "test.invalid",
		Logf: logger.Discard, AllNodesSameUser: true, AllOnline: true}
	control.HTTPTestServer = httptest.NewUnstartedServer(control)
	control.HTTPTestServer.Start()
	mac := &tsnet.Server{Dir: t.TempDir(), Hostname: "studio", ControlURL: control.HTTPTestServer.URL, UserLogf: logger.Discard}
	lc, err := mac.LocalClient()
	if err != nil {
		t.Fatal(err)
	}
	lc.OmitAuth = true // as in startNode
	st, err := lc.Status(t.Context())
	for ; err == nil && (st.BackendState != "Running" || len(st.TailscaleIPs) == 0); st, err = lc.Status(t.Context()) {
		time.Sleep(20 * time.Millisecond)
	}
	if err != nil {
		t.Fatal(err)
	}
	control.RequireAuth = true // the phone has to sign in
	cert, pin := selfCert()
	ln, err := mac.Listen("tcp", ":7455")
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		tl := tls.NewListener(ln, &tls.Config{Certificates: []tls.Certificate{cert}, MinVersion: tls.VersionTLS13, NextProtos: []string{alpn}, ClientAuth: tls.RequireAnyClientCert})
		for {
			c, err := tl.Accept()
			if err != nil {
				return
			}
			go func() { io.Copy(c, c); c.Close() }()
		}
	}()
	udp, err := mac.ListenPacket("udp", net.JoinHostPort(st.TailscaleIPs[0].String(), "7456"))
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		b := make([]byte, 2000)
		for {
			k, who, err := udp.ReadFrom(b)
			if err != nil {
				return
			}
			udp.WriteTo(b[:k], who)
		}
	}()
	macKey := st.Self.PublicKey
	admin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		on := r.URL.Query().Get("on") == "1"
		switch r.URL.Path {
		case "/signin":
			fmt.Fprint(w, control.CompleteAuth(r.URL.Query().Get("u")))
		case "/expire":
			for _, n := range control.AllNodes() {
				if n.Key != macKey {
					n.KeyExpiry = time.Time{}
					if on {
						n.KeyExpiry = time.Now().Add(-time.Minute)
					}
					control.UpdateNode(n)
				}
			}
		case "/approval":
			control.RequireMachineAuth = on
		case "/approve":
			for _, n := range control.AllNodes() {
				if !n.MachineAuthorized {
					fmt.Fprint(w, control.CompleteDeviceApproval("x", "x/admin", &n.Key))
				}
			}
		case "/block": // the tailnet's rules let in nothing but port 9
			rules := []tailcfg.FilterRule{{SrcIPs: []string{"*"}, DstPorts: []tailcfg.NetPortRange{{IP: "*", Ports: tailcfg.PortRange{First: 9, Last: 9}}}}}
			if !on {
				rules = tailcfg.FilterAllowAll
			}
			fmt.Fprint(w, control.AddRawMapResponse(macKey, &tailcfg.MapResponse{PacketFilter: rules}))
		case "/offline": // as every device but the Mac itself is told
			for _, n := range control.AllNodes() {
				if n.Key != macKey {
					fmt.Fprint(w, control.AddRawMapResponse(n.Key, &tailcfg.MapResponse{OnlineChange: map[tailcfg.NodeID]bool{control.Node(macKey).ID: !on}}))
				}
			}
		}
	}))
	j, _ := json.Marshal(farSide{control.HTTPTestServer.URL, st.TailscaleIPs[0].String(), pin, admin.URL})
	fmt.Printf("\nFAR SIDE %s\n", j)
	io.Copy(io.Discard, os.Stdin) // until the parent goes
	os.Exit(0)
}

func selfCert() (tls.Certificate, string) {
	k, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	tm := &x509.Certificate{SerialNumber: big.NewInt(1), NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour)}
	der, err := x509.CreateCertificate(rand.Reader, tm, tm, &k.PublicKey, k)
	if err != nil {
		panic(err)
	}
	leaf, _ := x509.ParseCertificate(der)
	h := sha256.Sum256(leaf.RawSubjectPublicKeyInfo)
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: k}, hex.EncodeToString(h[:])
}

// keychain stands in for the phone's.
type keychain struct {
	mu    sync.Mutex
	state []byte
	fails bool
}

func (k *keychain) save(b []byte) error {
	k.mu.Lock()
	defer k.mu.Unlock()
	if k.fails {
		return errors.New("locked")
	}
	k.state = bytes.Clone(b)
	return nil
}

func (k *keychain) read() []byte { k.mu.Lock(); defer k.mu.Unlock(); return bytes.Clone(k.state) }

type phone struct {
	t    *testing.T
	far  farSide
	mac  *exec.Cmd
	dir  string
	keys *keychain
	cert tls.Certificate
	*Bridge
}

func newPhone(t *testing.T) *phone {
	t.Helper()
	cmd := exec.Command(os.Args[0], "-test.run=^TestFarSide$", "-test.v")
	cmd.Env = append(os.Environ(), "SHIP_FAR_SIDE=1")
	in, _ := cmd.StdinPipe()
	out, _ := cmd.StdoutPipe()
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { cmd.Process.Signal(syscall.SIGCONT); in.Close(); cmd.Wait() })
	p := &phone{t: t, mac: cmd, dir: t.TempDir(), keys: &keychain{}}
	p.cert, _ = selfCert()
	sc := bufio.NewScanner(out)
	for sc.Scan() {
		if s, ok := strings.CutPrefix(sc.Text(), "FAR SIDE "); ok {
			json.Unmarshal([]byte(s), &p.far)
			break
		}
		if strings.Contains(sc.Text(), "FAIL") {
			t.Fatal(sc.Text())
		}
	}
	go io.Copy(io.Discard, out)
	if !strings.HasPrefix(p.far.Control, "http://127.0.0.1:") {
		t.Fatalf("not a local control server: %q", p.far.Control)
	}
	p.launch()
	return p
}

func (p *phone) launch() {
	p.t.Helper()
	b, err := Start(Config{StateDir: p.dir, Hostname: "ship-iphone", ControlURL: p.far.Control, State: p.keys.read(), Save: p.keys.save})
	if err != nil {
		p.t.Fatal(err)
	}
	p.Bridge = b
	p.t.Cleanup(func() { b.Stop(5 * time.Second) })
}

func (p *phone) admin(path string, q url.Values) string {
	p.t.Helper()
	r, err := http.Get(p.far.Admin + path + "?" + q.Encode())
	if err != nil {
		p.t.Fatal(err)
	}
	defer r.Body.Close()
	b, _ := io.ReadAll(r.Body)
	return string(b)
}

func on(b bool) url.Values {
	if b {
		return url.Values{"on": {"1"}}
	}
	return url.Values{}
}

func (p *phone) wait(what string, ok func(Status) bool) Status {
	p.t.Helper()
	for end := time.Now().Add(20 * time.Second); time.Now().Before(end); time.Sleep(10 * time.Millisecond) {
		if s := p.Status(); ok(s) {
			return s
		}
	}
	p.t.Fatalf("never %s: %+v", what, p.Status())
	return Status{}
}

func running(s Status) bool { return s.State == "Running" && s.Address != "" }

func (p *phone) signIn() Status {
	p.t.Helper()
	s := p.wait("offered a sign-in page", func(s Status) bool { return s.AuthURL != "" })
	if p.admin("/signin", url.Values{"u": {s.AuthURL}}) != "true" {
		p.t.Fatal("the page did not take the sign-in")
	}
	return p.wait("running", running)
}

// claim connects as the app does: from the port it was told to use.
func (p *phone) claim(r Relay, pin string) (*tls.Conn, error) {
	d := &net.Dialer{Timeout: 5 * time.Second, LocalAddr: &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1), Port: r.From}}
	return tls.DialWithDialer(d, "tcp4", fmt.Sprintf("127.0.0.1:%d", r.Port), &tls.Config{MinVersion: tls.VersionTLS13, NextProtos: []string{alpn},
		InsecureSkipVerify: true, Certificates: []tls.Certificate{p.cert}, VerifyConnection: func(cs tls.ConnectionState) error {
			h := sha256.Sum256(cs.PeerCertificates[0].RawSubjectPublicKeyInfo)
			if hex.EncodeToString(h[:]) != pin || cs.NegotiatedProtocol != alpn {
				return errors.New("pin refused")
			}
			return nil
		}})
}

func (p *phone) open(host string) *tls.Conn {
	p.t.Helper()
	r, err := p.Dial(host, 7455, 10*time.Second)
	if err != nil {
		p.t.Fatalf("dial: %v", err)
	}
	c, err := p.claim(r, p.far.Pin)
	if err != nil {
		p.t.Fatalf("TLS through the relay: %v", err)
	}
	p.t.Cleanup(func() { c.Close() })
	return c
}

func (p *phone) echo(c *tls.Conn) error {
	c.SetDeadline(time.Now().Add(10 * time.Second))
	if _, err := c.Write([]byte("hello")); err != nil {
		return err
	}
	b := make([]byte, 5)
	if _, err := io.ReadFull(c, b); err != nil {
		return err
	}
	if string(b) != "hello" {
		return fmt.Errorf("got %q", b)
	}
	return nil
}

func (p *phone) works(when string) {
	p.t.Helper()
	t0 := time.Now()
	c := p.open(p.far.Address)
	defer c.Close()
	if err := p.echo(c); err != nil {
		p.t.Fatalf("%s: %v", when, err)
	}
	p.t.Logf("%s: dial, TLS 1.3 and an echo in %v", when, time.Since(t0).Round(time.Millisecond))
}
