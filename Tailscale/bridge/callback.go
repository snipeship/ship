package main

/*
#include <stdlib.h>
#include "ship_tailscale_save.h"

// Go cannot call a C function pointer itself; this does.
static int ship_ts_call_save(ship_ts_save_fn f, const void *bytes, int count) { return f(bytes, count); }
*/
import "C"

import (
	"errors"
	"unsafe"
)

// saver hands the state to the app (the Keychain): 0 is kept.
func saver(f C.ship_ts_save_fn) func([]byte) error {
	return func(b []byte) error {
		var p unsafe.Pointer
		if len(b) > 0 {
			p = C.CBytes(b)
			defer func() {
				clear(unsafe.Slice((*byte)(p), len(b))) // keys: not left behind in freed memory
				C.free(p)
			}()
		}
		if C.ship_ts_call_save(f, p, C.int(len(b))) != 0 {
			return errors.New("the app could not keep it")
		}
		return nil
	}
}
