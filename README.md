<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Backer app icon">
</p>

<h1 align="center">Backer</h1>

<p align="center">
  <strong>Offload with certainty.</strong><br>
  A macOS menu bar app that copies your camera cards to your SSD, verifies every byte, and cleans up the card when it's safe.
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-0E2A21?style=flat-square">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-5.10%2B-0E2A21?style=flat-square">
  <img alt="License: PolyForm Shield" src="https://img.shields.io/badge/license-PolyForm%20Shield-D9FF43?style=flat-square&labelColor=0E2A21">
</p>

---

## Why Backer

Every photographer has a ritual after a shoot. Insert the card, make a folder, drag files over,
hope nothing went wrong, format the card. Backer turns that into one step and replaces the
*hoping* with a checksum.

1. **Insert a card.** Backer recognises it and pops up from the menu bar.
2. **Name the shoot.** That's the only thing you type.
3. **Backer copies and verifies.** Photos, videos and sidecars, with all metadata, into your own folder structure on your SSD.
4. **Clean up.** Only when every file is verified does Backer offer to empty and eject the card.

## Features

### Recognises your media
- **Remembered cards and drives.** Register your SD/CFexpress cards and SSDs once. Backer writes a
  small, hidden, encrypted label to each so it can tell a trusted card from a random USB stick.
  The label is opaque to anyone but your Backer install.
- **Survives in-camera formatting.** Formatting a card wipes its label. Backer then recognises the
  card by capacity and volume name, asks you once, and restores the label.
- **Finds your media automatically.** Backer scans the card for photos and videos, including shoots
  spread across several folders under one parent (`DCIM/100MSDCF`, `DCIM/101MSDCF`, ...).
  It counts photos, videos and sidecars, and shows the total size before you copy.
- **Per-card folders.** For each card you can pin where photos and videos live
  (for example `DCIM` for stills and `PRIVATE/M4ROOT/CLIP` for Sony video).

### Shows what's on the card
- Camera **make and model**, **lens**, and **artist / copyright** fields read straight from EXIF.
- Capture date range, file types (RAW, JPEG, HEIF, MP4, XAVC and more) and total size.

### Copies the way you organise
Destination folders come from a template you control:

```text
{YYYY}/{MM}/{DD} {shoot}            ->  2026/11/16 Wedding Anna & Tom
{YYYY}/{YYYY}-{MM}-{DD}_{shoot}     ->  2026/2026-11-16_Wedding Anna & Tom
{YYYY}/{MMMM}/{DD} {shoot} ({camera}) ->  2026/November/16 Wedding Anna & Tom (ILCE-7M4)
```

| Token | Meaning |
|---|---|
| `{YYYY}` `{YY}` | Year |
| `{MM}` `{MMM}` `{MMMM}` | Month as `11`, `Nov`, `November` |
| `{DD}` | Day of month |
| `{shoot}` | The shoot name you type |
| `{card}` | Name of the remembered card |
| `{camera}` | Camera model from EXIF |

Photos and videos can go into separate subfolders (names configurable), and you can choose
whether the date comes from today or from the capture date.

### Verifies everything
- Every file is hashed with **SHA-256** while it's read from the card, then read back from the SSD
  (bypassing the disk cache) and hashed again.
- File metadata travels along: extended attributes, Finder tags, creation and modification dates.
  EXIF/XMP inside the files is untouched because the bytes are identical.
- Differences are never hidden. Every mismatch, missing file or read error is listed per file,
  and the card **cannot** be cleaned while anything is off.

### Picks up where it left off
Pulled the card out? SSD disconnected? Mac went to sleep? Backer keeps a journal of every job.
Reconnect the media and Backer offers to **resume**. Files that were already verified are skipped,
half-written files are discarded and copied again.

### Cleans up safely
After a fully verified copy, one button removes the copied files from the card and ejects it.
Backer only deletes files whose checksum matched on the SSD.

Cameras keep their own index on the card, and Backer keeps it consistent:

- **Sony** (`PRIVATE/M4ROOT/MEDIAPRO.XML`): entries of removed XAVC clips are taken out, together
  with their leftover thumbnails and metadata files. The remaining entries stay untouched.
- **Sony** (`AVF_INFO/`): this binary image database can't be edited safely. When the card is
  empty after cleaning, Backer clears it and the camera rebuilds it on the next insert. If media
  is left on the card, the camera may ask to *Recover Image DB*; confirm and it's fixed.
- Clip thumbnails (`THMBNL`) and proxies (`SUB`) travel with their videos and aren't counted as photos.

Want to empty a card without copying it? Choose **Empty only…** on the card. Backer removes the
photos, videos and sidecars it found, updates the camera database and ejects the card.

Every removal asks you to type **verwijderen** (or **delete** in English) before the button works.

Formatting the card in your camera before the next shoot is still the cleanest start.

### Lives in your menu bar
- Light and dark mode, following your system.
- Opens at login.
- Notifications when a known card or SSD is connected, and when a copy finishes while the window is minimised.
- When both a known card and SSD are connected, a compact window drops down from the menu bar
  and closes itself after 5 seconds if you don't touch it. Start a copy and it grows into a
  progress view you can minimise at any time.

## Install

Backer is built from source. You need macOS 14 or later and Xcode 16 or later
(plus [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`).

```bash
git clone git@github.com:dylan-dingjan/backer.git
cd backer
make install
```

`make install` builds a Release version, copies **Backer.app** to `/Applications` and opens it.
On first launch Backer adds itself to your login items, so it's always waiting in the menu bar.
You can turn that off in Settings → Algemeen.

### First run

Backer opens with a short onboarding: pick a language, see how it works, link your SSD and
cards, and choose a folder structure. Media you link there is recognised from then on.

You can run the onboarding again any time from **Settings → General → Restart…**, either
keeping your linked cards, SSDs and settings, or starting from scratch. Starting from scratch
never touches the photos already on your SSD.

### Language

Backer speaks Dutch and English. Choose **System**, **Nederlands** or **English** in the
onboarding or under **Settings → General**; the switch is instant. Month names in folder names
and the default `Photos`/`Videos` folder names follow the language.

### Other commands

```bash
make build      # Release build
make test       # Run the core test suite
make run        # Build and (re)start Backer without installing
```

The core logic (scanning, templates, copying, verification, labels) lives in a separate Swift
package, `BackerCore`, with its own tests, so you can work on it without the UI.

## How the media label works

When you register a card or drive, Backer writes a hidden file to the root of the volume. Its
contents are encrypted and authenticated with **AES-GCM**, using a key stored in your macOS
Keychain. That gives you three things:

- Nobody can read what's in it.
- It can't be forged or edited without the key.
- A label copied to another card doesn't match that card's identity, so it's rejected.

No label can survive a full format, so Backer always has the capacity and name fallback
described above.

## Privacy

Backer runs entirely on your Mac. No network access, no analytics, no accounts.

## License

Backer is source-available under the [PolyForm Shield License 1.0.0](LICENSE.md).

In plain words (the license text is what counts):

- ✅ Use Backer for free, personally **and** professionally (for paid shoots too).
- ✅ Read, modify and build the code, and share your changes.
- ❌ Sell Backer, or offer it, or a product built from it, as a competing product or service.

Copyright (c) 2026 Dylan.
