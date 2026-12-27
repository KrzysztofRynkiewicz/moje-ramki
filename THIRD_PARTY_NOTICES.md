# Third-party notices

Moje ramki is free software under the GNU General Public License, version 3
only (GPL-3.0-only). The full text is in `LICENSE`. It comes
with no warranty.

The licence follows from what the app is made of: its protocol code is a
derivative work of the two GPL projects below.

## unframeo

- https://github.com/borje/unframeo, commit `4c5815eb314e1fde80805724b7bf7db506bc24b5`
- Copyright (C) 2026 Borje Granberg
- GNU General Public License, version 3 or later

`SecureTunnel.swift`, `Pairing.swift` and `FrameSession.swift` in
`MojeRamki/Frameo` are a port of parts of its `internal/sdg` and
`internal/frameo` packages. Changes made in December 2026:

- translated from Go to Swift, on Apple's Network framework and Swift
  concurrency;
- reduced to pairing and to sending photos over the local network; relayed
  sending, reading, hiding and deleting photos, and reactions are left out;
- frames are found with the system's Bonjour service instead of a multicast
  socket.

The test vectors in `MojeRamkiTests/ProtocolTests.swift` come from the same
project. `TestSupport/fakeframe` builds on its test packages, which are
downloaded when the script runs.

## opensdg

- https://github.com/Sonic-Amiga/opensdg
- Copyright (C) Pavel Fedin
- GNU General Public License, version 3

unframeo's `internal/sdg` is itself a port of this C library. Its README states that the code is licensed under GPL v3 and that any
commercial use, or use against the interests of the owner of
SecureDeviceGrid, is prohibited. That statement is reproduced here for transparency. Moje ramki does not add a
non-commercial restriction of its own, and separate terms governing Frameo's
services may apply.

## Stillframe

- https://github.com/i6-xx/stillframe, GPL-3.0-only

Consulted for how it applies the protocol on a phone: trying one server at a
time, the 2560-pixel limit for photos, and the link inside a frame's QR code
(`FrameoQr.java`). `FriendCode.swift` reads the same link but was written anew.

## TweetNaCl

- https://tweetnacl.cr.yp.to, version 20140427, public domain
- Daniel J. Bernstein, Bernard van Gastel, Wesley Janssen, Tanja Lange, Peter
  Schwabe, Sjaak Smetsers

Included unchanged in `MojeRamki/Frameo/NaCl`.

## Fonts

- Bricolage Grotesque: Copyright 2022 The Bricolage Grotesque Project Authors
  (https://github.com/ateliertriay/bricolage)
- Figtree: Copyright 2022 The Figtree Project Authors
  (https://github.com/erikdkennedy/figtree)

Both are under the SIL Open Font License 1.1. The texts are next to the fonts in
`MojeRamki/Resources/Fonts`.

## Trademarks

This project is independent and is not affiliated with, sponsored by, or
endorsed by Frameo or Trifork. Frameo, SecureDeviceGrid and all other
trademarks belong to their respective owners.
