<p align="center"><img src="docs/icon.png" width="160" alt="Sada icon"></p>

# Sada (صدى)

A small Mac app for reciting Quran with a live mosque-style sound. One microphone in,
one pair of headphones or speakers out, with voice cleanup, echo and reverb you hear
while you recite. Like the preset on a mosque mixer, without the mixer.

## Install

1. Download **[Sada.zip](https://github.com/hsznzas/sada/releases/latest/download/Sada.zip)** and double-click it.
2. Drag **Sada** into your **Applications** folder.
3. Open it. The first time, macOS says it can't check the app, because it is not from the App Store.
   Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
4. Press **Start**. macOS asks to use the microphone. Click **Allow**.

Needs macOS 14 (Sonoma) or newer. Works on Apple silicon and Intel Macs.

## Updates

Sada checks for a new version a few times a day. When one is out, a bar appears at the top:
click **Install and restart**. Your presets and settings stay. No need to delete the old app.
You can also check any time from the **Sada** menu → **Check for Updates…**

Every update is signed. Sada checks that signature before installing, so a file that was
changed or swapped on the way is refused.

## Use it

1. Pick your **Microphone** and where to **Listen on** (headphones are best).
2. Pick a preset on the left, then press **Start** (⌘↩).
3. Raise **Mic boost** until the Mic meter is mostly green. Set **Listening volume**.
4. Adjust any knob. Press **Save as preset…** to keep your own sound.

Speakers work, but a live mic near speakers can howl. Keep the volume low.
Bluetooth headphones add a delay you will notice.

## Build from source

```
./build.sh            # makes build/Sada.app
./build.sh --install  # also copies it to /Applications
swift test            # runs the sound tests offline (no mic needed)
swift tools/make-icon.swift   # redraws the icon
```

Debug aids: `Sada snapshot out.png` renders the window to an image;
`Sada selftest "mic name" "output name"` runs the live path muted for 3 seconds and
prints levels and delay.

## Releasing (maintainer)

`./release.sh 1.1 "What changed"` runs the tests, builds, zips, signs the zip with the
release key in the Keychain, tags, pushes and creates the GitHub release. Installed copies
pick it up on their next check. The release key and the "Sada Release" signing certificate
live only in the maintainer's Keychain and are never committed.

## How it works

- Signal path: mic → mono → EQ → leveler/noise gate → echo → reverb → safety limiter → output.
- Built on Apple's own audio units: AUNBandEQ, AUDynamicsProcessor, AUDelay, AUMatrixReverb, AUPeakLimiter.
- On a Mac one audio engine drives one device. When the mic and the output are different
  devices, Sada joins them into a hidden private "aggregate" device (the output keeps the
  clock, the mic is drift-corrected, and a channel map keeps a headset's own mic out).
  It is removed when you press Stop or quit.
- Reverb "Hall size" is in seconds, measured: Matrix Reverb rings about 55 s per second of
  its Large Size setting. Parameter ranges come from the live units, not the SDK header.
- The built-in presets are starting points checked by measurement. Adjust them by ear.

## License

MIT
