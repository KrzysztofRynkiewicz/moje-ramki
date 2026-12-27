// SPDX-License-Identifier: GPL-3.0-only

package sdgtest

import "net"

// AddPairingAs is AddPairing for a device whose key is chosen by the caller, so
// the same device can also be reached directly.
func (g *Grid) AddPairingAs(long KeyPair, otpForGrid string, pair PeerHandler) {
	g.mu.Lock()
	defer g.mu.Unlock()
	g.otps[otpForGrid] = &device{long: long, pair: pair}
}

// ServeLocal answers direct connections on ln the way a frame does. Only a
// client whose key passes known gets past the handshake.
func ServeLocal(ln net.Listener, long KeyPair, known func(Key) bool, h PeerHandler) {
	for {
		nc, err := ln.Accept()
		if err != nil {
			return
		}
		go func() {
			defer nc.Close()
			t := newTunnel(nc, long)
			if t.handshake(NeedProtocol) != nil || t.Protocol() != "framedump_local" || !known(t.clientLongPK) {
				return
			}
			h(t)
		}()
	}
}

// Client is the long-term key the caller proved it holds.
func (t *Tunnel) Client() Key { return t.clientLongPK }
