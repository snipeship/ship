package tsbridge

import (
	"bytes"
	"context"
	"net"
	"testing"
	"time"
)

func loopback(t *testing.T) *net.UDPConn {
	t.Helper()
	c, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Close() })
	return c
}

func port(c *net.UDPConn) int { return c.LocalAddr().(*net.UDPAddr).Port }

func TestLane(t *testing.T) {
	p := newPhone(t)
	app, stranger := loopback(t), loopback(t)
	_, err := p.Lane(context.Background(), p.far.Address, 7456, port(app), 300*time.Millisecond)
	wantCode(t, "a lane before the sign-in", err, NeedsSignIn)
	p.signIn()
	l, err := p.Lane(context.Background(), p.far.Address, 7456, port(app), 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	to := &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: l.Port}
	buf := make([]byte, 2000)
	ask := func(c *net.UDPConn, b []byte, wait time.Duration) []byte {
		c.WriteToUDP(b, to)
		c.SetReadDeadline(time.Now().Add(wait))
		k, _, err := c.ReadFromUDP(buf)
		if err != nil {
			return nil
		}
		return buf[:k]
	}
	// The lane's largest packet, whole: under the tailnet's own limit.
	big := bytes.Repeat([]byte{7}, 1200)
	ok := false
	for range 10 {
		if ok = bytes.Equal(ask(app, big, time.Second), big); ok {
			break
		}
	}
	if !ok {
		t.Fatal("1,200 bytes did not come back")
	}
	if ask(stranger, []byte("me too"), 500*time.Millisecond) != nil {
		t.Fatal("another app's packet was carried")
	}
	back := 0
	t0 := time.Now()
	for i := range 300 {
		if b := ask(app, []byte{byte(i), 1}, time.Second); len(b) == 2 && b[0] == byte(i) {
			back++
		}
	}
	if back < 290 {
		t.Fatalf("%d of 300 came back", back)
	}
	t.Logf("%d of 300 there and back, %v each", back, (time.Since(t0) / 300).Round(time.Microsecond))

	l.Close()
	l.Close()
	if ask(app, []byte("x"), 500*time.Millisecond) != nil {
		t.Fatal("open after it was closed")
	}
	_, err = p.Lane(context.Background(), "100.100.1.1", 7456, port(app), 3*time.Second)
	wantCode(t, "a lane to nobody", err, UnknownPeer)
	if _, err = p.Lane(context.Background(), p.far.Address, 7456, 0, time.Second); err == nil {
		t.Fatal("a lane for no port")
	}
	if l, err = p.Lane(context.Background(), p.far.Address, 7456, port(app), 5*time.Second); err != nil {
		t.Fatal(err)
	}
	p.Stop(5 * time.Second)
	c, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: l.Port})
	if err != nil {
		t.Fatalf("its port is held after the stop: %v", err)
	}
	c.Close()
}
