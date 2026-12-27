# Moje ramki

A native iPhone and iPad app that sends photos straight from the phone to
Frameo digital photo frames on the same Wi-Fi network. No extra server, no
computer in between, no account, and no changes to the frames' software.

The interface is in Polish ("Moje ramki" means "My frames"). Polish build and
install instructions are in [README.pl.md](README.pl.md).

## The problem

Frameo frames are a popular gift for family members who are not into tech.
The usual way to fill them is the official Frameo phone app. I wanted something simpler and more private for my own
frames: pick photos, tap one button, and have them go straight to the frames over the home
Wi-Fi.

## Features

- **Pick many photos at once.** Hundreds of photos can be picked from the
  library. They are fetched up to four at a time (photos stored in iCloud are
  downloaded first) and converted one by one to limit memory use, with a
  progress bar. **Send** can be tapped while photos are still loading: sending
  starts automatically when they are ready, skipping any photo that could not
  be loaded.
- **Send to several frames in one go.** Choose any number of saved frames;
  they are served one after another, and frames that fail for the same reason
  share one clear error message.
- **Add a frame by scanning its QR code** (or typing the 10-digit code from
  the frame's "Add friend" screen). Frames can be renamed or removed with a
  long press.
- **Direct photo transfer.** Prepared photos go straight from the phone to
  paired frames found with Bonjour on the local network, over an encrypted
  connection. The app has no fallback that relays photos through Frameo's
  servers. (What a frame does with photos afterwards, for example its own
  optional cloud backup, depends on the frame's settings.)
- **Less metadata.** Photos (including HEIC) are re-encoded as upright sRGB
  JPEGs with the longer side capped at 2560 px. The original metadata,
  including location, is discarded. The frame separately receives the capture
  date (or the current time if it is unknown) and, as the sender name, the device name iOS reports
  (usually a generic name such as "iPhone").
- **Safe retries.** When you retry the current batch, photos a frame has
  already confirmed are skipped. This is remembered only while the app is
  running.
- **Keys stay on the device.** The phone's key pair and the list of frames
  live in a single Keychain item that is device-only (not synced to iCloud
  Keychain).

## How it works

Frameo frames use SecureDeviceGrid, a protocol that is not publicly
documented. The protocol code in this app is a Swift port of parts of the
open-source projects [unframeo](https://github.com/borje/unframeo) (Go) and
[opensdg](https://github.com/Sonic-Amiga/opensdg) (C).

| Step | Network |
| --- | --- |
| Adding a frame (once per frame) | Frameo's pairing servers, which are the only ones that know which frame shows a given code. They receive the code without its last three digits; the phone and the frame then prove to each other, inside an encrypted tunnel, that they both know the full code. The servers' key is pinned. During pairing the servers also learn the app's long-term public key (a persistent identifier for this install) and, as with any internet connection, the phone's IP address. No photos pass through. |
| Sending photos | Directly to the paired frame. The phone finds the frame via Bonjour (`_frameo._tcp`) and opens a direct, mutually authenticated encrypted connection to it (cellular is excluded). Photos are never uploaded to Frameo's pairing servers and there is no cloud-relay fallback; normal operation requires the phone and the frame to be on the same local network. |

## Architecture

```
MojeRamki/
  MojeRamkiApp.swift      App entry point, wires the model to the real services
  Frameo/                 Protocol layer (no UI)
    Crypto.swift          Curve25519 / XSalsa20 / Poly1305 helpers and the device identity
    NaCl/                 TweetNaCl (public domain) plus a small C shim
    SecureTunnel.swift    CurveCP-style encrypted tunnel (TELL, WELC, HELO, COOK, VOCH, REDY, MESG)
    Pairing.swift         One-time pairing through Frameo's servers using the frame's code
    FrameFinder.swift     Finds paired frames on the LAN with Bonjour
    FrameSession.swift    Direct session with one frame: header, chunked upload, receipts
    FrameoError.swift     Errors shown to the user, grouped by cause
    PacketSocket.swift    Length-prefixed TCP packets on Apple's Network framework
    Protobuf.swift        The small subset of the protobuf wire format the protocol needs
    FriendCode.swift      Parses the code and the QR link shown by a frame
  Model/
    AppModel.swift        App state: frames, selection, sending, per-frame progress and errors
    PhotoLoader.swift     Fetches picked photos (also from iCloud) a few at a time
    PhotoPreparer.swift   HEIC/any format to resized sRGB JPEG, metadata removed
    Vault.swift           Keychain storage for the key pair and the frame list
    Polish.swift          Polish plural forms
  Views/                  SwiftUI screens: main, add frame, QR scanner, confirmation, theme
  Resources/              App icon, fonts (SIL OFL), in-app licence screen
  Info.plist
MojeRamkiTests/           Unit tests, including protocol test vectors from unframeo
MojeRamkiUITests/         End-to-end UI tests in the simulator against stand-in frames
TestSupport/              Stand-in Frameo server and frames built from unframeo's test code
Distribution/             Optional script for internal TestFlight uploads
project.yml               XcodeGen spec (the .xcodeproj is generated from it)
```

Swift 6 with strict concurrency, SwiftUI, Apple's Network framework, iOS 17+.
No third-party Swift packages.

## Building

Requirements: a Mac with Xcode 26 or newer, an iPhone or iPad with iOS 17 or
newer, and an Apple account.

1. Open `MojeRamki.xcodeproj` in Xcode.
2. In **Signing & Capabilities** for the **MojeRamki** target, choose your own
   team and set a unique bundle identifier. The repository ships with the
   placeholder `com.example.mojeramki.app` (set in `project.yml` as
   `APP_BUNDLE_ID`).
3. Select your device and press **⌘R**. On first launch, allow local network
   access when iOS asks; without it the app cannot see the frames.

After adding or removing files, regenerate the project with
[`xcodegen`](https://github.com/yonaskolb/XcodeGen).

### Tests

- Unit tests: **⌘U** in Xcode (UI tests are skipped when the stand-in frames
  are not running).
- UI tests (needs Go): `TestSupport/run-ui-tests.sh "iPhone 17"`. The script
  builds a stand-in Frameo server and four stand-in frames from unframeo's test
  packages, then drives the app in the simulator through pairing, picking
  photos, sending and error cases. It never connects to a real frame.
  The UI tests pick photos from the simulator's photo library, and the stand-in
  frames save the photos they receive, a log and test screenshots under
  ignored folders (`TestSupport/fakeframe/.work/`, `*.xcresult`). Use a dedicated simulator without personal photos or real pairings (the tests
  erase and replace the app's saved frames), run them on a trusted network,
  and never commit those folders.

### TestFlight (optional)

`Distribution/upload-to-testflight.sh` archives the app and uploads it for
internal TestFlight testing. All credentials are read from environment
variables (`APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_PATH`,
optional `BUNDLE_ID`); none are stored in the repository. The app includes cryptographic code. This repository makes no
export-exemption declaration (`ITSAppUsesNonExemptEncryption` is not set).
Determine the applicable export requirements and provide any required
information in App Store Connect before distribution. Use an App Store Connect
API key with the narrowest role that supports cloud signing and upload, and
keep it outside the repository.

## Limitations

- The Frameo protocol is not public, so a frame software update may break the
  app.
- The phone and the frame must be on the same network. Guest networks or
  client isolation on the router usually block the connection.
- If the connection drops right before a frame confirms a photo, sending again
  may store that one photo twice.
- Videos are not sent; for Live Photos only the still image is sent.

## How it was built

The app was built in one day with AI tools:

- **Grok Bot**, my personal agent, turned my idea into a detailed brief and
  coordinated the work.
- **Grok Build** cloud agent researched the protocol, wrote the Swift code and
  tests, ran them in the iOS simulator, and iterated on bugs found in testing.
- The three screens were first designed as mockups in Claude Design.

## License

GNU General Public License v3.0 only (GPL-3.0-only), because the protocol
code is a derivative work of [unframeo](https://github.com/borje/unframeo) and
[opensdg](https://github.com/Sonic-Amiga/opensdg). See [LICENSE](LICENSE) and
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the projects and fonts
used. The upstream opensdg README contains a statement prohibiting commercial use.
It is reproduced here for transparency; this project does not add a
non-commercial restriction of its own. Separate terms governing Frameo's
services may apply.

This project is independent and is not affiliated with, sponsored by, or
endorsed by Frameo or Trifork. All trademarks belong to their respective
owners.
