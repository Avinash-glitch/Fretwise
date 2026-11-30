# Fretwise – iPhone app (v0.2)

A SwiftUI app for iPhone with five tabs:

| Tab | What it does |
| --- | --- |
| **Tuner** | Pick any tuning (13 built in, plus your own). Pluck a string: it finds the string, shows the note, a needle and a big **Tune UP / Tune DOWN** with how far. Ticks each string once it's in tune. A4 calibration 430–450 Hz. |
| **Retune** | Choose *From* and *To* tunings. Shows each string's move ("String 6: E2 → D2, down 2 semitones"), the order to tune in, and warnings when a string goes dangerously high. Optional **Measure my strings first** listens to each string so the plan starts from where your guitar really is. Also lists the quickest tunings to reach from where you are. |
| **Drums** | *Drum pitch*: per-drum target notes (kick, snare, toms, editable) and tighten/loosen advice. *Even out lugs*: tap near each tension rod; it compares them and tells you which rods to tighten or loosen. |
| **Chords** | Type a chord (`Cmaj7`, `F#m`, `G/B`) for shapes in your current tuning, or type a shape (`x32010`, `8 10 10 9 8 8`) to find its name. Shows the chord's mood, chords in the same key, colour variations, borrowed chords, example progressions, and how many fingers move to reach each one. |

| **Camera** | Selfie camera: you see yourself playing. After a one-time 4-tap calibration of the neck, it tracks your fingertips, works out the string and fret under each one, and names the chord live. One tap opens that chord's family and vibes in the Chords tab. |

### Using the Camera tab

1. Prop the phone up about a metre away, facing you, and open **Camera**.
2. Hold the guitar so the headstock and the 5th fret are in view, and keep it still.
3. Calibrate by tapping, in order: the thickest string at the nut, the thinnest string at the nut, then the thickest and thinnest strings at the marker fret (5th by default; change it with the stepper before tap 3).
4. Play a chord. Green dots show the fingertips it has placed on a string and fret. The name appears once the shape has held steady for about half a second.

Good to know:
- Strings with no finger on them count as **open**. If a chord leaves the low strings out (C, D, Am), it tries muting them to find the cleanest name.
- A camera can't see a flat barre finger pressing every string, so switch on **Index finger is a barre** for barre chords.
- If you move the guitar a lot, tap **Calibrate** again. Better light and a plain background help the hand tracking.

## Run it on your iPhone

You need a Mac with **Xcode 16 or newer** (free from the Mac App Store) and an iPhone on **iOS 17 or newer**.

1. Unzip, then double-click **Fretwise.xcodeproj**.
2. In Xcode, click **Fretwise** at the top of the left sidebar → target **Fretwise** → **Signing & Capabilities**. Under *Team*, choose your Apple ID (add it with *Add an Account…* if needed).
   - The bundle identifier is `com.avinashkannan.fretwise`. If Xcode says it is unavailable, change *Bundle Identifier* to something unique.
3. Plug your iPhone in with a cable. On the iPhone, turn on **Settings → Privacy & Security → Developer Mode** (it restarts the phone).
4. In Xcode's top bar, pick your iPhone as the run destination and press **▶ Run** (⌘R).
5. First launch only: on the iPhone go to **Settings → General → VPN & Device Management**, tap your Apple ID and **Trust**. Then open the app and allow the microphone (and the camera when you first open the Camera tab).

With a free Apple ID the app stops opening after 7 days; just press Run in Xcode again. A paid Apple Developer membership removes that and lets you use TestFlight.

The simulator works for the Chords tab, but the tuners and the camera need a real iPhone.

## If the build fails

This version was written without access to a Mac, so Xcode may flag a few small errors on the first build. Copy the red error messages (or a screenshot of Xcode's Issue navigator, ⌘5) and send them back. They are usually one-line fixes.

## How the code is organised

```
Fretwise/
  FretwiseApp.swift           App entry, tabs, mic on/off per tab
  Audio/
    PitchDetector.swift     YIN pitch detection (Accelerate/vDSP)
    AudioInput.swift        Microphone, smoothing, drum-hit detection
  Music/
    NoteMath.swift          Notes ⇄ MIDI ⇄ Hz
    Tuning.swift            Built-in + custom tunings (saved on device)
    RetunePlanner.swift     Up/down per string, order, warnings, nearest tunings
    ChordEngine.swift       Chord names, shape finder, chord families and vibes
  Camera/
    CameraModel.swift       Front camera + Apple Vision hand tracking
    NeckCalibration.swift   4-tap neck mapping, fret spacing maths
    CameraChordReader.swift Fingertips → string/fret → chord, steadying
  Views/                    One file per screen
```

Everything runs on the phone. Nothing is recorded or sent anywhere.

## Optional: AudioKit pitch tracker

The app has its own tracker and can also use AudioKit's. To enable AudioKit:

1. In Xcode: File → Add Package Dependencies.
2. Add `https://github.com/AudioKit/AudioKit` (Up to Next Major from 5.6.0), with the **AudioKit** product added to the **Fretwise** target.
3. Add `https://github.com/AudioKit/SoundpipeAudioKit` the same way, with the **SoundpipeAudioKit** product added to **Fretwise**.
4. Build. On the Tuner tab, open the sliders menu (top right) → Pitch engine → AudioKit. The line under the tuning name shows which engine is listening.

Without the packages the app builds as normal and the AudioKit option stays greyed out.

## Voice entry for custom tunings (one setting in Xcode)

In the custom tuning editor, "Say the notes" listens and fills in the strings. Add this once:
Fretwise target → **Info** tab → **+** → **Privacy - Speech Recognition Usage Description** → value: `Fretwise listens when you say the notes of a tuning.`
