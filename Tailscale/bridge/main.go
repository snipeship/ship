// The C surface of tsbridge, built with -buildmode=c-archive by Scripts/build-tailscale.sh. One Bridge a process. Every char* returned is the caller's to give back to
// ship_ts_free. Every call blocks: never from the main thread.
package main

/*
#include <stdlib.h>
#include "ship_tailscale_save.h"
*/
import "C"

import (
	"context"
	"encoding/json"
	"io"
	"log"
	"sync"
	"time"
	"unsafe"

	"ship/tailscale/tsbridge"
)

var (
	starting sync.Mutex // one start or stop at a time
	mu       sync.Mutex
	bridge   *tsbridge.Bridge
	dials    = map[C.int]func(){} // what ends each dial, under mu: while it goes on, and while its way in is open
)

func ending(id C.int, end func()) { mu.Lock(); defer mu.Unlock(); dials[id] = end }

// ended takes id's entry out: nil when it was called off before.
func ended(id C.int) func() {
	mu.Lock()
	defer mu.Unlock()
	end := dials[id]
	delete(dials, id)
	return end
}

// The library's own lines name interfaces, peers and addresses. Nothing of it belongs in the phone's log.
func init() { log.SetOutput(io.Discard) }

func current() *tsbridge.Bridge { mu.Lock(); defer mu.Unlock(); return bridge }

func set(b *tsbridge.Bridge) { mu.Lock(); defer mu.Unlock(); bridge = b }

func words(err error) *C.char {
	if err == nil {
		return nil
	}
	return C.CString(err.Error())
}

// NULL on success (or when already started), else what went wrong. state, count: what save last got.
//
//export ship_ts_start
func ship_ts_start(stateDir, hostname, ifName *C.char, state unsafe.Pointer, count C.int, save C.ship_ts_save_fn) *C.char {
	starting.Lock()
	defer starting.Unlock()
	if current() != nil {
		return nil
	}
	b, err := tsbridge.Start(tsbridge.Config{StateDir: C.GoString(stateDir), Hostname: C.GoString(hostname),
		State: C.GoBytes(state, count), Save: saver(save), Interface: C.GoString(ifName)})
	if err != nil {
		return words(err)
	}
	set(b)
	return nil
}

// JSON of tsbridge.Status. Polled.
//
//export ship_ts_status
func ship_ts_status() *C.char {
	s := tsbridge.Status{State: "Stopped"}
	if b := current(); b != nil {
		s = b.Status()
	}
	j, _ := json.Marshal(s)
	return C.CString(string(j))
}

// Asks for a sign-in page after a key ran out.
//
//export ship_ts_login
func ship_ts_login() *C.char {
	if b := current(); b != nil {
		return words(b.Login())
	}
	return C.CString("not started")
}

// The 127.0.0.1 port that now leads to host:port, for one connection from the port *from within 5 s; or below 0, one of tsbridge's codes.
// id: the caller's number for this dial, never used twice, for ship_ts_cancel.
//
//export ship_ts_dial
func ship_ts_dial(id C.int, host *C.char, port, timeoutMs C.int, from *C.int) C.int {
	b := current()
	if b == nil {
		return tsbridge.NotRunning
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ending(id, cancel)
	r, err := b.DialContext(ctx, C.GoString(host), int(port), time.Duration(timeoutMs)*time.Millisecond)
	if ended(id) == nil {
		r.Drop()
		return tsbridge.NotRunning
	}
	if err != nil {
		return C.int(tsbridge.Code(err))
	}
	ending(id, r.Drop)
	time.AfterFunc(10*time.Second, func() { ended(id) }) // the way in has closed by itself
	*from = C.int(r.From)
	return C.int(r.Port)
}

// The 127.0.0.1 port that now carries datagrams to host:port and back, for the app's port from alone; or below 0, one of tsbridge's codes.
// Open until ship_ts_cancel(id), or a minute in which the app sends nothing.
//
//export ship_ts_lane
func ship_ts_lane(id C.int, host *C.char, port, from, timeoutMs C.int) C.int {
	b := current()
	if b == nil {
		return tsbridge.NotRunning
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ending(id, cancel)
	l, err := b.Lane(ctx, C.GoString(host), int(port), int(from), time.Duration(timeoutMs)*time.Millisecond)
	if ended(id) == nil {
		l.Close()
		return tsbridge.NotRunning
	}
	if err != nil {
		return C.int(tsbridge.Code(err))
	}
	ending(id, l.Close)
	return C.int(l.Port)
}

// Nobody wants that dial any more: it ends at once, or the way in that it opened closes, unless a connection came through it. Harmless at any time.
//
//export ship_ts_cancel
func ship_ts_cancel(id C.int) {
	if end := ended(id); end != nil {
		end()
	}
}

//export ship_ts_network_changed
func ship_ts_network_changed(ifName *C.char) {
	if b := current(); b != nil {
		b.NetworkChanged(C.GoString(ifName))
	}
}

// The return to the foreground. 1 when the node heard nothing for silenceMs and a fresh one took its place.
//
//export ship_ts_resume
func ship_ts_resume(ifName *C.char, silenceMs C.int) C.int {
	if b := current(); b != nil && b.Resume(C.GoString(ifName), time.Duration(silenceMs)*time.Millisecond) {
		return 1
	}
	return 0
}

// Signs out and forgets the keys. The keys go even when Tailscale could not be told, which is what a returned text says.
//
//export ship_ts_logout
func ship_ts_logout() *C.char {
	if b := current(); b != nil {
		return words(b.Logout())
	}
	return nil
}

// 1 when all of it ended within limitMs; it goes on ending by itself otherwise.
//
//export ship_ts_stop
func ship_ts_stop(limitMs C.int) C.int {
	starting.Lock()
	defer starting.Unlock()
	b := current()
	set(nil)
	if b == nil || b.Stop(time.Duration(limitMs)*time.Millisecond) {
		return 1
	}
	return 0
}

//export ship_ts_free
func ship_ts_free(p *C.char) { C.free(unsafe.Pointer(p)) }

func main() {}
