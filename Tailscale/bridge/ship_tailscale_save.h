#ifndef SHIP_TAILSCALE_SAVE_H
#define SHIP_TAILSCALE_SAVE_H
// Keeps the state (the keys included), or with NULL and 0 forgets it. Called from any thread, one call at a time. 0: done.
typedef int (*ship_ts_save_fn)(const void *bytes, int count);
#endif
