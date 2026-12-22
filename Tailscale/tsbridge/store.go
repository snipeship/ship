package tsbridge

import (
	"encoding/json"
	"errors"
	"maps"
	"sync"

	"tailscale.com/ipn"
)

// store is where Tailscale's library keeps everything it has to remember between launches: the
// machine's and the node's private keys and the profile around them. It lives in memory and goes, whole, to the
// app at each change (Config.Save, the Keychain on a phone), so no key is ever in a file.
//
// One store serves every node of a Bridge. A node that a fresh one replaced goes on shutting down for a while;
// its view is retired first, so what it still writes can never undo what the fresh one wrote.
type store struct {
	mu   sync.Mutex
	kept map[ipn.StateKey][]byte
	save func([]byte) error
}

// openStore reads what Save last got. Nothing, or something that is no state of ours, starts afresh: the person signs in again.
func openStore(state []byte, save func([]byte) error) *store {
	s := &store{kept: map[ipn.StateKey][]byte{}, save: save}
	if len(state) > 0 && json.Unmarshal(state, &s.kept) != nil {
		s.kept = map[ipn.StateKey][]byte{}
	}
	return s
}

// clear forgets everything and has the app forget it (Save with nothing).
func (s *store) clear() error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.kept = map[ipn.StateKey][]byte{}
	return s.save(nil)
}

func (s *store) view() *storeView { return &storeView{store: s} }

// storeView is the store as one node sees it (ipn.StateStore).
type storeView struct {
	store   *store
	retired bool // under store.mu
}

// setRetired: from now on what this node writes is dropped.
func (v *storeView) setRetired(on bool) {
	v.store.mu.Lock()
	defer v.store.mu.Unlock()
	v.retired = on
}

func (v *storeView) ReadState(id ipn.StateKey) ([]byte, error) {
	v.store.mu.Lock()
	defer v.store.mu.Unlock()
	b, ok := v.store.kept[id]
	if !ok {
		return nil, ipn.ErrStateNotExist
	}
	return append([]byte{}, b...), nil
}

// WriteState keeps the change only once the app has saved it: a key the next launch would not find must not be used in this one.
func (v *storeView) WriteState(id ipn.StateKey, b []byte) error {
	s := v.store
	s.mu.Lock()
	defer s.mu.Unlock()
	if v.retired {
		return nil
	}
	next := maps.Clone(s.kept)
	if b == nil {
		delete(next, id)
	} else {
		next[id] = append([]byte{}, b...)
	}
	all, err := json.Marshal(next)
	if err != nil {
		return err
	}
	if err := s.save(all); err != nil {
		return errors.Join(errors.New("the state was not saved"), err)
	}
	s.kept = next
	return nil
}
