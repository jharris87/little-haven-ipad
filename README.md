# Little Haven · native iPad edition

A from-scratch **SwiftUI** rebuild of Little Haven (see `LITTLE_HAVEN_PROJECT_GUIDE.md`) made for iPad: every picture is drawn live in code and every sound is synthesized live, so there are no image or audio files to license or download.

## What's inside

| Area | Files |
| --- | --- |
| App, launch, navigation | `LittleHaven/App/LittleHavenApp.swift` |
| Home, tiles, favorites | `LittleHaven/Views/HomeView.swift` |
| Pip the companion | `LittleHaven/Views/Companion.swift` |
| Play screen (toolbar, choice strip, Tools sheet, cards, pause) | `LittleHaven/Play/PlayScreen.swift`, `PlayContext.swift` |
| Seven activities | `LittleHaven/Activities/*.swift` |
| My Voice, message cards | `LittleHaven/Views/VoiceViews.swift` |
| Take a break, gentle endings | `LittleHaven/Views/RestViews.swift` |
| Caregiver settings, Havens, gate | `LittleHaven/Views/CaregiverViews.swift` |
| Live synthesizer (instruments, ambience, music bed) | `LittleHaven/Audio/SynthCore.swift` |
| Audio engine (hall reverb + echo), speech, haptics | `LittleHaven/Audio/SoundEngine.swift` |
| Saved Havens and settings | `LittleHaven/Model/AppModel.swift` |

### Sound design
`SynthCore` renders up to 40 voices on the audio thread: FM crystal bells, wooden marimba, a plucked Karplus-Strong harp, warm pads, bubble pops, water bloops, sand grains, slime squelches, elastic twangs and more. Soundscapes (rain, wind, brook, birdsong, crickets, riverbank) and a slowly gliding background chord with sparkling bells are generated continuously. Everything is pentatonic, so any combination sounds musical, and it all runs through a large-hall reverb and a soft echo. Caregivers control quiet effects, softer sounds, background music and a Soft / Medium / Full ceiling.

## Building without a Mac (Codemagic)

The Xcode project is generated from `project.yml` by XcodeGen on Codemagic's Mac, so nothing Xcode-specific lives in this folder.

1. Put this folder in a Git repository (GitHub, GitLab or Bitbucket) and add it as an app in Codemagic.
2. Run the **"iPad compile check"** workflow first. It needs no Apple signing and shows any compile errors (the code was written on Windows, where Swift cannot be compiled).
3. In App Store Connect create an app with bundle ID **`org.jonespetroleum.littlehaven`** (or change it in `project.yml` and `codemagic.yaml`).
4. Run **"iPad → TestFlight"**. It uses the same App Store Connect integration named `Codemagic` as your other app, signs the build and uploads it. Add yourself as an internal tester in TestFlight.

## Requirements
- iPadOS 18 or later (uses `MeshGradient`).
- Xcode 16 or later on the build machine (Codemagic `xcode: latest`).

## Not included yet
- Photo-based communication cards and personal Haven photos (symbols are used instead).
- An in-app gallery; saved pictures go straight to the Photos app when a caregiver allows saving.
- Purchases or ads (none, as in the original).
