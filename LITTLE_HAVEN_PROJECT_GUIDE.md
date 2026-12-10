# Little Haven — Complete Project Guide

**Project snapshot:** December 9, 2026  
**Current source release:** Build 008.3 · application version 1.6.3  
**Primary platform:** iPad · additional implementations for iPhone, Android, and web  
**Framework:** Expo SDK 58, React Native, React, TypeScript, and Expo Router

This guide describes the project currently present in this repository. It combines the product brief, feature reference, developer handoff, operating instructions, and release plan. Implemented behavior is distinguished from proposed monetization and unfinished App Store preparation. It is documentation, not a replacement for the source code or a claim that the app has passed Apple review.

## Contents

1. [Purpose and design principles](#1-purpose-and-design-principles)
2. [Current release and implementation status](#2-current-release-and-implementation-status)
3. [The experience from launch to ending](#3-the-experience-from-launch-to-ending)
4. [Activity reference](#4-activity-reference)
5. [Communication and My Voice](#5-communication-and-my-voice)
6. [Profiles, favorites, and caregiver controls](#6-profiles-favorites-and-caregiver-controls)
7. [The Haven companion](#7-the-haven-companion)
8. [Sensory settings and accessibility](#8-sensory-settings-and-accessibility)
9. [Audio system and sound assets](#9-audio-system-and-sound-assets)
10. [Artwork, photos, and local storage](#10-artwork-photos-and-local-storage)
11. [Technical architecture and source map](#11-technical-architecture-and-source-map)
12. [Windows installation and Expo Go](#12-windows-installation-and-expo-go)
13. [Development and maintenance](#13-development-and-maintenance)
14. [Testing and performance](#14-testing-and-performance)
15. [Troubleshooting](#15-troubleshooting)
16. [Build history](#16-build-history)
17. [App Store preparation and monetization](#17-app-store-preparation-and-monetization)
18. [Known limits and priorities](#18-known-limits-and-priorities)
19. [Related files and references](#19-related-files-and-references)

## 1. Purpose and design principles

Little Haven is a sensory play and personal communication application for children and young people. It provides a familiar place to explore touch, color, movement, sound, creative expression, and quiet breaks. Caregivers can adapt the experience to the person using it.

The project does not establish clinical effectiveness or claim to diagnose or treat a condition. Its practical focus is a comfortable, customizable play experience and accessible ways to express needs.

Core product principles:

- **The child controls the pace.** There are no scores, streaks, mandatory goals, leaderboards, or disappointed companion reactions.
- **Communication stays close.** My Voice and Take a break have predictable locations. Communication can interrupt an activity.
- **Comfort is adjustable.** Sound, movement, visual complexity, colors, appearance, and feedback can be adapted for each Haven.
- **Touch belongs to the activity.** Dragging inside a game should manipulate its materials rather than scroll the page.
- **Choices stay recognizable.** Activity modes are separated from secondary tools and caregiver configuration.
- **Favorites improve access.** Favorites appear first without hiding the rest of the caregiver-visible collection.
- **Personalization stays local.** The current application has no account service, remote profile synchronization, advertising SDK, or purchase system.

The interface uses rounded surfaces, vector illustrations, soft environmental detail, and color accents. Reduced motion and gentle colors are part of the experience rather than separate activity variants.

## 2. Current release and implementation status

| Item | Current repository value |
| --- | --- |
| Product name / Expo slug | Little Haven / `little-haven` |
| Build label | Build 008.3 |
| Application version | `1.6.3` |
| iOS build number | `14` |
| Android version code | `14` |
| Expo dependency | `^58.0.22` |
| React Native | `0.88.1` |
| React | `19.3.0` |
| TypeScript | `~6.0.3` |
| Navigation entry | `index.js` imports `expo-router/entry` |
| URL scheme | `little-haven` |
| iPad support | `ios.supportsTablet: true` |
| Orientation | Default/adaptive; not locked to one orientation |
| Package installation | npm with `package-lock.json` |
| Source archive | `releases/Little-Haven-Build-008.3.zip` |

Implemented areas include all seven activities, personal Havens, communication cards and photos, local artwork saving, caregiver sensory preferences, favorites, the companion, gentle endings, shared play, sound variation, and the redesigned play controls.

The project has recorded passing automated tests and production bundle exports. A bundle export does not create a signed, installed App Store application. The repository does not currently contain an iOS bundle identifier, an `eas.json` release configuration, or an implemented purchase flow. Apple Developer membership and App Store Connect account state have not been verified from this repository.

## 3. The experience from launch to ending

### Launch and Home

The app loads saved Havens and sensory preferences behind a branded welcome screen. There is no intentional waiting period. Standalone builds also use the native splash configuration in `app.json`; Expo Go displays its own native launch experience before the project starts.

Home presents the active Haven, the companion when enabled, favorite shortcuts, and the full caregiver-visible activity collection. My Voice and Take a break remain available below the scrolling Home content. Caregivers can reorder activities, hide individual activities, and select larger activity tiles.

### Entering an activity

Each play screen has a consistent structure:

1. Home, activity title, Haven identity, and the optional companion in the header.
2. Pause/Resume, temporary sound control, Tools, and a small activity-favorite star.
3. An illustrated choice strip where the activity has materials, modes, brushes, instruments, or sound collections.
4. The interactive canvas.
5. Configurable communication cards.
6. My Voice, Take a break, All done, and Caregiver navigation.

Ripple Pond has no unnecessary mode selector. The other activities label their strips Materials, Fidgets, Brushes, Bubble play, Instruments, or Sound collections.

### Choices versus Tools

Primary choice strips are visible on entry so children can recognize the available modes. Tapping the strip heading collapses it into a short summary; tapping again expands it. Narrow layouts can scroll the choices horizontally.

Secondary actions live in a separate **Tools** sheet, closed by default. Groups include Touch & play, Your drawing, and Paint colors. The sheet overlays the world instead of shrinking its canvas. Done, an outside tap, or the modal's back-dismissal mechanism closes it. Opening Tools does not itself change the pause state.

The separate **Caregiver** navigation pauses play. Communication, visiting the companion, backgrounding, and endings have their own pause behavior. Closing a communication message or returning from a companion visit does not automatically resume play.

### Breaks and endings

Take a break opens a quiet resting experience. All done can offer a gentle ending, with an optional 10-, 20-, 30-, or 60-second countdown. The child can finish immediately, cancel, take a break, or return to the activity.

The countdown freezes when paused or backgrounded. Completion offers choices rather than automatically sending the child Home. Reduced motion keeps the ending illustration still. There are no surprise ending sounds or automatic session limits.

## 4. Activity reference

### 4.1 Ripple Pond

**Purpose:** quiet exploration of water, touch, and gentle environmental responses.

- Up to five fingers create ripples.
- Fish gently follow the latest touch.
- Flowers open when touched, and leaves respond to ripples.
- Clear resets the scene; + Ripple provides a button alternative to touching the canvas.
- Optional Play Together creates a shared ripple from opposite-side touches.
- Sound, pause, gentle colors, slow pace, complexity-sensitive environmental detail, and reduced motion are respected.

Primary component: `src/components/PlaySurface.tsx`, with `PondLife.tsx` and `SceneDetails.tsx`.

### 4.2 Bubble Garden

**Purpose:** bubble exploration without a score or required outcome.

| Mode | Behavior |
| --- | --- |
| Grow & pop | Touch to grow bubbles and tap floating bubbles to pop them. |
| Gentle bubbles | Bubbles appear gradually; spawning does not itself start sound. |
| Giant bubbles | Larger bubbles need a sustained hold of approximately 700 ms to pop. |

Tools include Clear, + Bubble, and Pop a bubble. Assistive actions provide an alternative to the longer hold. Pause stops spawning and movement. The bubble mode belongs to the active Haven and can also be saved as a Home favorite.

Primary component: `src/components/PlaySurface.tsx`.

### 4.3 Light Trails

**Purpose:** temporary light play and optional retained drawing.

Four brushes are available: Rainbow, Stars, Glitter, and Ribbon. The brush strip is separate from drawing tools.

- Fading trails provide transient touch feedback.
- Keep drawing retains up to 1,000 marks for the current creation.
- Undo stroke removes a complete gesture rather than one isolated mark.
- Kept drawings fit the canvas after rotation without stretching; touches in letterboxed margins are ignored.
- A kept canvas must be cleared before switching back to fading trails, protecting it from an accidental mode change.
- Saving must first be enabled by a caregiver. It is off by default.

To save: enable Allow saving artwork, enter Light Trails, open Tools, enable Keep drawing, draw, and choose Save picture. Caregiver approval applies when the optional gate is enabled.

Native saves become PNGs in the local gallery. Browser saves open a PNG preview and an explicit Download PNG control. Unsaved drawings are lost when leaving the activity or reloading; favorite brushes and remembered settings are separate from saved artwork.

Primary components and helpers: `PlaySurface.tsx`, `KeptDrawing.tsx`, `src/utils/drawing.ts`, and `src/utils/artwork.ts`.

### 4.4 Musical Stars

**Purpose:** explore melody and chords through touch.

Nine stars provide pentatonic notes across two registers: C4, D4, E4, G4, A4, C5, D5, E5, and G5. Instruments are Crystal chimes, Wooden keys, and Harp.

Several fingers can create chords. Sliding between stars changes notes. Labeled star buttons support assistive activation. Quiet mode preserves visual responses, and reduced motion suppresses size changes. Optional Play Together connects touches on opposite sides through a gentle chord.

The chosen instrument is remembered per Haven and can be saved as a favorite shortcut. Returning to the activity does not intentionally trigger a note.

Primary component: `src/components/MusicalStars.tsx`.

### 4.5 Digital Sensory Playground

**Purpose:** explore six different interactive materials.

| Material | Main interaction |
| --- | --- |
| Kinetic sand | Rake paths through grains, displace them along a stroke, and let them settle. |
| Water | Swirl the surface and create local currents with independent touches. |
| Slime | Stretch the material locally and let it return with a damped spring. |
| Bubbles | Pop a bubble and continue with another. |
| Paint | Draw soft color ribbons from each finger's path. |
| Floating objects | Pick up shapes, carry them, and release them to glide. |

The **Materials** strip exposes all six choices directly, independently of Tools. The selected material has a separate favorite star. Start fresh and gesture alternatives remain in Tools; Paint adds visible color swatches.

Simple, Balanced, and Rich sand budgets are **50, 113, and 189 grains**. These are rounded reductions of 30% from the previous 72, 162, and 270 counts. Other materials use different budgets. Paint retains the most recent 360 dabs. Up to five simultaneous touches are processed.

Changing materials starts a fresh scene. The selected material is remembered, but its live simulation and unsaved paint are not restored after leaving. Playground Paint is sensory play; Light Trails is the artwork-saving activity.

Primary component: `src/components/TactileWorld.tsx`; simulations live in `src/utils/tactile.ts`, `sand.ts`, and `balls.ts`.

### 4.6 Sound Garden

**Purpose:** control gentle musical and environmental sounds through illustrated plants.

Collections are Gentle tones, Rain & wind, and Nature. Five tone objects use C–D–E–G–A. Environmental collections include rain, wind, birdsong, brook, riverbank, and evening crickets.

Touch an ambience plant to start a loop and touch it again to stop. Several plants can play together. Ambience ramps in gradually. Stop all sounds is in Tools; the temporary sound control stays in the play toolbar.

Pause, mute, backgrounding, and leaving stop sounds. Resuming does not intentionally restart loops. The saved collection is remembered for the Haven. App volume ceilings allocate gain across channels; they do not guarantee a physical sound-pressure level at the listener's ears.

Primary component: `src/components/SoundGarden.tsx`.

### 4.7 Pocket Fidgets

**Purpose:** repeatable, open-ended touch actions.

- **Pop board:** toggle soft domes in either direction.
- **Spinning wheel:** turn and gently spin a wheel with damped momentum.
- **Elastic bands:** stretch bands and let them return.
- **Bouncing balls:** pick up, hold, carry, release, and gently throw balls.
- **Patterns:** change tiles into repeating visual patterns.

The Fidgets strip is independent of Tools. Gesture alternatives include Spin wheel, Stretch band, Lift next ball, and individual Lift/Release ball controls. These alternatives supplement direct interaction rather than replacing it.

Reduced motion permits deliberate placement while stopping automatic bouncing or drift. There is no scoring, completion pressure, or mandatory timer.

Primary component: `src/components/TactileWorld.tsx`.

## 5. Communication and My Voice

The eight core communication phrases are Stop, Help me, Water, Too loud, I need a break, I like this, More please, and All done. Core phrases cannot be removed or renamed.

Caregivers can add up to **16 custom phrases**, such as “I want my headphones” or “Please sit with me.” Cards can use a symbol and familiar photo. Favorite cards appear first; caregivers can arrange cards within their grouping.

Up to four cards can appear below play. Defaults are Help me, Too loud, I need a break, and All done. The full My Voice board provides the remaining words.

Selecting a communication card pauses play and displays the message. Speech uses the separate communication-speech preference; game Quiet mode does not automatically disable speech. Too loud pauses without rewriting the saved sound settings. Break and All done cards connect to their corresponding flows.

Relevant files: `VoiceBoard.tsx`, `InPlayCommunication.tsx`, `src/app/voice.tsx`, and `src/app/voice-editor.tsx`.

## 6. Profiles, favorites, and caregiver controls

### Personal Havens

Up to **six Havens** can be stored on a device. Each has a name, accent color, optional photo, and separate profile preferences. The active Haven owns its communication cards, activity visibility/order, favorites, companion, remembered play choices, sensory settings, sound preferences, ending preferences, and gallery references.

The last Haven cannot be removed. New Havens inherit the current caregiver-gate choice and otherwise use starting defaults. Existing legacy data is migrated into the first Haven. Switching Havens does not transfer a live game simulation or an unsaved drawing.

### Favorite shortcuts

Two related favorite systems are available:

| Favorite type | Examples | Location of star |
| --- | --- | --- |
| Whole activity | Ripple Pond, Musical Stars | Home activity card or play toolbar |
| Individual choice | Kinetic Sand, Bouncing Balls, Harp, Ribbon | Beside the choice-strip heading |

An outline star is not saved; a gold filled star is saved. The icon is 25 pixels within a 44-pixel touch target. Screen-reader labels describe the action and target explicitly.

There are **24 individual-choice shortcuts**: six materials, five fidgets, four brushes, three bubble modes, three instruments, and three sound collections. A shortcut selects its exact choice even if a different choice was played most recently.

All seven activities can be favorited, and intentionally removing all favorites is allowed. Favorites appear above All activities; they never act as a default filter hiding the full collection. Caregiver-hidden activities are excluded from displayed favorites.

### Caregiver gate

The optional gate uses a three-second press-and-hold and an assistive accessibility action. It protects caregiver screens and guarded actions, including favorite changes and artwork saving where applicable. It relocks on Home, entry to play, and backgrounding.

This is an accidental-tap guard, not a password, verified adult identity check, or sufficient purchase-compliance mechanism by itself. The current gate defaults to off. A future purchase area needs its own deliberate design and testing.

Relevant files: `src/state/profileModel.ts`, `profile.tsx`, `playFavorites.ts`, `FavoriteButton.tsx`, and `CaregiverGate.tsx`.

## 7. The Haven companion

The default friend is **Pip**, mint colored, with a sprout accessory. Caregivers can change its name, choose mint/lilac/sky/peach, select sprout/star/flower, choose a cozy or larger size, and control whether it appears beside play.

Gentle, Still, and Hidden options adapt its presence. The companion occupies reserved header space rather than covering the interactive canvas.

Direct taps cycle through a wave, smile, and cuddle. These reactions are silent, settle after about 1.4 seconds, and replace the previous reset timer rather than queueing effects. Still and reduced motion suppress scaling while preserving face/message feedback. Direct header taps do not pause the activity.

**Visit** is a separate action that opens the companion's space and pauses play when invoked from an activity. Choices include Say hello, Sit with me, Breathe together, My words, and Take a quiet break. There are no rewards, demands, streaks, or unhappy reactions to disengagement.

Relevant files: `HavenCompanion.tsx`, `CompanionArt.tsx`, `src/state/companionModel.ts`, `src/utils/companionTap.ts`, and `src/app/companion.tsx`.

## 8. Sensory settings and accessibility

### Starting defaults

| Setting | Default |
| --- | --- |
| Quiet game effects | Off |
| Communication speech | On |
| Caregiver reduced-motion preference | Off; device Reduce Motion takes priority |
| Gentle colors | Off |
| Slower pace | On |
| Larger communication cards | Off |
| Softer sound effects | On |
| Visual complexity | Balanced / `medium` |
| App sound ceiling | 30% |
| Appearance | Follow device |
| Haptics | On, Light touch |
| Artwork saving | Off |
| Gentle endings | On, 20 seconds |
| Play Together | Off |

Available sound ceilings are 15%, 30%, and 50%. Individual activities can be Regular, Softer, or Muted. Sound Studio supports auditioning and preferred touch variations. Communication speech remains independently controllable.

Presets include Quiet & Gentle, Colorful & Musical, and Still & Simple. They provide starting points without replacing the user's communication-speech or card-size choices.

### Haptic behavior

Haptics apply to deliberate interactions, respect the saved preference, and use shared throttling and at most one pending request. The older default is migrated once using `hapticsRevision: 2`; later Off and Softer choices are retained.

The native iPad path is treated as unsupported for built-in device vibration. Expo Go cannot add a missing haptic motor. Supported phones may produce feedback, subject to hardware and system settings. The app's test says that vibration was requested; an API success cannot establish that it was physically felt. Separate accessories are outside this implementation.

### Accessibility scope

Implemented accommodations include explicit labels, selected/expanded states, communication cards, large-card options, reduced motion, quiet play, button alternatives to some gestures, a gate accessibility action, and scalable vector art. These features are not a claim of accessibility certification. VoiceOver, large text, native modal focus, physical reachability, and iPad Split View still require device evaluation.

## 9. Audio system and sound assets

The project contains **154 finished WAV assets**. Touch banks own eight finished variants each. Musical Stars has three nine-note instruments, and Sound Garden provides tones and longer environmental loops.

The audio pipeline combines edited sample-based foley and original synthesis. Variation selection reduces immediate repetition, preferred-variation lists constrain choices, and a voice allocator limits simultaneous touch sounds to three. Texture-specific gaps throttle drag-triggered playback. Pause/quiet changes invalidate pending play requests so late asynchronous seeks should not restart an old sound.

Related activities may use separate excerpts from the same original recording. Eight finished variations do not imply eight independent recording sessions. Device volume, speakers, headphones, and the listening environment still determine physical loudness.

| File or folder | Responsibility |
| --- | --- |
| `src/hooks/useTouchSound.ts` | Touch players, variation selection, request invalidation, volume, and failure state |
| `src/utils/audioPolicy.ts` | Variation bags, texture gaps, and voice budgets |
| `src/utils/activityAudio.ts` | Activity mapping, preferred choices, and per-activity gain |
| `src/state/soundCatalog.ts` | Bundled asset references and sound families |
| `src/state/soundDurations.ts` | Duration information used by allocation |
| `assets/sounds/sound-manifest.json` | Asset metadata, levels, source references, and hashes |
| `audio-source/curated/` | Curated PCM excerpts and source metadata for rebuilding |

Offline regeneration commands:

```powershell
node scripts/build-sound-library.cjs
node scripts/make-sound-sampler.cjs
```

The first command rewrites generated sound assets/catalog information; run it deliberately and review the result. The second creates a tester montage. Normal installation does not need FFmpeg or fresh source downloads. The optional acquisition helper `prepare-foley.cjs` has separate original-download and FFmpeg requirements.

Recordings have their own CC0 or CC BY licenses. Attribution includes Kenney, Vinrax, Thimras, Ylmir, and dklon. Preserve `AUDIO_CREDITS.md`, source attribution, modification notices, and applicable license files when distributing the project. The root `LICENSE` contains an MIT notice attributed to Expo; confirm project ownership and the final distribution notices before publication rather than assuming that notice resolves every asset's rights.

## 10. Artwork, photos, and local storage

### Photos and artwork

Photo selection uses the image-library picker, not the camera. Images are resized, compressed, and stored as local JPEG data URLs. The helper first resizes to width 384; larger results receive a smaller 192-width pass. Images exceeding the final size bound are rejected.

Native artwork capture creates PNG files in the app's document storage. A Haven can reference up to 24 gallery pictures. System sharing is an explicit caregiver action; a shared/exported copy is outside the private gallery and is not removed by deleting the gallery entry. Browser PNG downloads do not populate the native gallery.

### Persistence model

| Data | Current mechanism |
| --- | --- |
| Haven library | AsyncStorage root key `little-haven.havens.v4` |
| Legacy profile migration | `little-haven.profile.v3` |
| Legacy sensory preference migration | `little-haven.preferences.v2` |
| Larger snapshots | Chunk keys plus a `haven-chunks-1` manifest |
| Native saved images | PNG files in the app document directory |
| Local card/Haven photos | JPEG data URLs within profile data |

The chunk writer writes new chunks before committing the root manifest, then attempts to remove the previous chunks. Text splitting keeps emoji surrogate pairs together. Manifest validation caps the count at 64 chunks and rejects missing/unknown data. A latest-write queue serializes/coalesces saved snapshots.

`cleanProfile`, `cleanLibrary`, and related helpers normalize loaded and edited values, restore required core cards, validate saved identifiers, limit counts, and prevent hiding/removing the final available activity/Haven.

Local storage is not an encrypted cloud backup. There is no implemented user-facing full-profile export/import or synchronization service. Uninstalling, clearing app/site storage, or losing the device can lose profiles and pictures. Preserve the installed app when updating and export important creations separately. Review actual SDK behavior and OS backup behavior before making public privacy claims.

## 11. Technical architecture and source map

### Runtime composition

The root layout wraps the screens in:

```text
SafeAreaProvider
  ProfileProvider
    PreferencesProvider
      ThemeProvider
        Screens / Expo Router Stack
          current route
```

`ProfileProvider` owns the active Haven library, mutations, persistence queue, readiness, storage errors, and temporary caregiver-unlocked state. `PreferencesProvider` exposes the active Haven's sensory settings, migration of older preferences, and system Reduce Motion. `ThemeProvider` resolves light/dark appearance. Startup waits on readiness rather than a fabricated timer.

Play routes validate the activity ID and key their activity instance by Haven plus activity. `PlaySession` supplies temporary mute/shared-play state; `PlayControlsState` controls the tools sheet. Activity components own their live scene state.

### Repository layout

```text
little-haven/
  src/
    app/                 Expo Router screens
      play/[activity].tsx
      _layout.tsx
    components/          Activities, companion, communication, and shared UI
    hooks/               Audio, haptic, and active-play lifecycle hooks
    state/               Profiles, preferences, catalogs, favorites, and theme
    utils/               Simulation, drawing, storage, photos, and policies
  assets/                Icons, finished sound assets, and manifest
  audio-source/curated/   Rebuildable PCM sources and source metadata
  scripts/               Audio generation, sampler, and benchmark tools
  tests/                 Node regression tests
  licenses/              Included recording license notices
  releases/              Source ZIPs, samplers, previews, and benchmark records
  app.json               Expo/native configuration
  package.json           Dependencies and commands
  package-lock.json      Locked dependency resolution
  index.js               Expo Router entry
  tsconfig.json
  eslint.config.js
```

### Routes

| Route | Screen |
| --- | --- |
| `/` | Home, favorites, activity collection |
| `/play/[activity]` | Pond, bubbles, trails, stars, playground, garden, or fidgets |
| `/voice` | Full communication board |
| `/voice-editor` | Personal communication editor |
| `/break` | Quiet break |
| `/settings` | Caregiver sensory preferences |
| `/profiles` | Haven management |
| `/home-editor` | Activity visibility, order, tile size, favorites |
| `/companion` | Friend personalization and startup preview |
| `/gallery` | Native saved creations |
| `/sound-studio` | Sound-bank auditioning and comfort choices |
| Unmatched route | `+not-found.tsx` fallback |

### Important implementation files

| Area | Main files |
| --- | --- |
| Shared play interface | `PlayModePicker.tsx`, `PlayControls.tsx`, `FavoriteButton.tsx`, `ui.tsx` |
| Theme-aware primitives | `ThemeNative.tsx`, `state/theme.tsx`, `state/themeModel.ts` |
| Touch lifecycle | `hooks/usePlayActive.ts`, `utils/play.ts` |
| Material and ball simulation | `TactileWorld.tsx`, `utils/tactile.ts`, `utils/sand.ts`, `utils/balls.ts` |
| Frame scheduling | `utils/frameClock.ts` |
| Haptic dispatch | `hooks/useTouchFeedback.ts`, `utils/deviceHaptics.ts`, `utils/hapticPolicy.ts` |
| Shared interaction | `utils/together.ts` |
| Local data | `utils/havenStorage.ts`, `utils/storageChunks.ts`, `utils/latestWriteQueue.ts` |
| Creation media | `utils/photos.ts`, `utils/artwork.ts`, `utils/drawing.ts` |
| Endings and words | `GentleEnding.tsx`, `InPlayCommunication.tsx`, `VoiceBoard.tsx` |

## 12. Windows installation and Expo Go

### Prerequisites

- Windows with Node.js suitable for the project's SDK; the repository guide specifies Node 22.17 or newer.
- npm, included with the usual Node installation.
- A physical iPad and an Expo Go version compatible with SDK 58, or a matching development build.
- A shared local network for the normal LAN workflow.

SDK 58 is the project's version, not a claim that it is the latest Expo release. Check current [Expo Go availability](https://expo.dev/go); the iOS App Store version may move beyond an older SDK.

Extract the source archive into a working folder. Avoid nesting it inside an existing `node_modules` directory or copying old dependency folders between releases.

```powershell
cd C:\Users\james\little-haven
npm ci
npx expo start --clear --go
```

Keep PowerShell open. Scan the QR code with the iPad camera and open it in the compatible Expo Go app. Permit Node on the intended private network if Windows prompts. The iOS Simulator does not run on Windows; a physical iPad works with the development server.

If PowerShell blocks command shims:

```powershell
npm.cmd ci
npx.cmd expo start --clear --go
```

If LAN connectivity fails, try the documented tunnel workflow:

```powershell
npx expo start --tunnel --go
```

Expo may prompt to install its tunnel helper. For a local browser preview:

```powershell
npm run web
```

Use the URL printed by the running server. `localhost:8082` has been used during development but is not a permanent application requirement. If a port is occupied, stop the old server or deliberately choose another port. Ctrl+C stops the server.

### Updating the project

Preserve the installed application's data, replace/update source files, run `npm ci`, and restart Metro with `--clear`. Avoid deleting app storage as a routine troubleshooting step. Check the Home footer for Build 008.3.

Expo Go is a development host. A public App Store build is a separate signed application with its own identity and storage container; do not assume Expo Go's saved profiles will transfer automatically.

## 13. Development and maintenance

The repository's `AGENTS.md` is the implementation guide. Read it before changing code.

- Use Expo Router for navigation and keep non-route helpers outside `src/app/`.
- Read the Expo major version from `package.json`, then consult that version's docs before changing Expo or React Native API usage.
- Install SDK-compatible dependencies with `npx expo install <package>`.
- The current project uses npm. If it is intentionally migrated to Bun with `bun.lock`, follow the repository's `bunx` rule.
- Generated `ios/` and `android/` projects are not currently part of the source workflow. Configure native behavior through Expo config/plugins rather than creating those directories by hand.
- Check native-module compatibility before assuming a dependency works in Expo Go.
- Keep passwords, signing keys, API secrets, and store credentials out of the source archive.

Common commands:

```powershell
npm run lint
npm run typecheck
npm test
npx expo-doctor
npx expo export --platform all
```

`expo export` checks production bundling; it does not sign or upload the app. `expo-doctor` is a diagnostic and was not rerun as part of creating this guide.

When changing saved data, add normalization/migration behavior rather than assuming every installed profile matches today's type. When changing an activity, preserve communication, quiet/reduced-motion behavior, pause/background cleanup, and touch coordinate handling.

## 14. Testing and performance

### Existing automated coverage

The project has 12 test files, with **62 tests passing when rechecked on December 9, 2026**. Lint and typecheck also passed on that date. Coverage includes drawing gestures, profile migrations and limits, personal photos/cards, favorite shortcuts, sound metadata, audio variation/voice allocation, balls and sand, shared touches, frame timing, companion settings/taps, haptic policies, and chunked persistence.

Tests use Node's test runner and TypeScript stripping. They validate pure behavior and assets; they do not simulate a physical touch screen or measure native rendering.

Build 008.3's earlier recorded checks include iOS/Android/web production exports. Those exports and the browser checks were not repeated while preparing this documentation. Recorded browser QA exercised every activity's tools sheet, stable canvas sizing while tools opened, the choice strips, favorite star states, light/dark layouts, and retained drawing controls. See `VERIFICATION.md` for the detailed evidence and device checklist.

### Performance approach

- Fixed 30 Hz simulation scheduling is coordinated with display frames.
- Frame catch-up is capped rather than replaying a long stall in one burst.
- Sand uses full-stroke raking, spatial collision lookup, and sleep when settled.
- Simulations have bounded particles, touches, marks, or paint dabs.
- The tactile choice strip is outside the frame-updated scene component.
- Audio requests use cooldowns, variation bags, and a voice budget.
- Haptic requests are throttled and do not form an unbounded queue.

Run the isolated benchmark with:

```powershell
node --experimental-strip-types scripts/benchmark-performance.mjs
```

Historical reports use different sand budgets. They are not a controlled FPS comparison and exclude rendering, native audio, device temperature, and browser/native scheduling differences.

### Release acceptance on real hardware

Before a public release, test the standalone build on the oldest intended iPad and a newer iPad. Cover portrait/landscape, resize/Split View, multi-finger dragging, floating-object pickup, ball holds/releases, long sand sessions, heat, background/resume, system audio interruptions, communication speech, photo picking, PNG saving/sharing, low storage, VoiceOver, large text, reduced motion, dark mode, and first launch without a development server.

Record device model, OS version, app build, settings, reproduction steps, expected result, actual result, and severity for each issue. Testers' sound-comfort feedback remains necessary even when WAV validation passes.

## 15. Troubleshooting

| Symptom | What to check |
| --- | --- |
| The iPad cannot connect | Shared Wi-Fi, private-network firewall access, running Metro, correct QR code/port; try tunnel if needed. |
| Expo reports an SDK mismatch | Confirm SDK 58-compatible Expo Go or use a matching development build. |
| Old interface or sounds appear | Stop the old server, run `npm ci`, restart with `--clear`, and verify the build footer. |
| No vibration on iPad | The implemented native iPad path does not support built-in device vibration; use visual/audio feedback. |
| No sound | Check device media volume/silent behavior, global Quiet, temporary mute, activity Mute, pause, and the first deliberate touch. |
| My Voice speaks while games are quiet | Communication speech is intentionally controlled separately. |
| Missing modes | Expand the named choice strip; on a narrow screen scroll it horizontally. Modes are not inside Tools. |
| No Save picture action or it is disabled | Enable artwork saving, turn on Keep drawing, add a mark, and satisfy caregiver approval if enabled. |
| A material resets | Changing materials starts a fresh scene. Remembered choice does not mean saved live simulation. |
| No favorite appears | Confirm the active Haven, filled star, and that the caregiver has not hidden the parent activity. |
| Choices disappear after restart | Check storage-error messages and free space. Avoid clearing data before preserving anything important. |
| A game resumes paused | Use Resume; backgrounding, communication, visits, and caregiver navigation deliberately pause play. |
| Sand feels slow | Lower complexity, compare on the same device/settings, and collect a native performance trace before increasing counts. |

## 16. Build history

This is a feature-level summary from the conversation, current source, tests, and release files, not an exhaustive commit log. Build 001 was the working starting point and has no separate archive in the current `releases/` listing.

| Build | Main development direction |
| --- | --- |
| 001 | Initial working experience that later revisions were intended to preserve. |
| 002 and variants | Ripple Pond, Bubble Garden, Light Trails, communication/sensory settings, then sound/color and touch-flow refinements. |
| 003 | Personalized My Voice/photos, retained drawing, richer pond/bubble choices, Home customization, caregiver gate, and Musical Stars. |
| 004 | My Haven profiles, in-play communication, gentle endings, iPad refinement, Sensory Playground, Sound Garden, and Pocket Fidgets. |
| 005–006 | Iteration on graphics, dark appearance, haptics, audio variety, and sound tooling. |
| 007 | Companion foundation, remembered choices, per-activity sounds, environmental polish, Play Together, and requested activity corrections. |
| 007.1 | Further touch/simulation refinements reflected in physics and gesture regression coverage. |
| 008 | More prominent/customizable companion, startup presentation, and performance work. |
| 008.1 | Direct companion tap reactions, enabled haptic defaults with device guidance, and 30% fewer sand grains. |
| 008.2 | Collapsed controls plus whole-activity and individual-choice favorites above the complete Home collection. |
| 008.3 | Illustrated primary choice strips, separate tools sheets, compact star controls, and light/dark visual refinement. |

Older ZIPs are snapshots, not a substitute for choosing the latest source. Current application behavior is defined by Build 008.3 and the files on disk.

## 17. App Store preparation and monetization

### Current release-readiness position

The next recommended stage is a native TestFlight beta after release setup. The repository's passing bundle checks do not establish a signed native build, complete store metadata, or App Review approval.

Preparation still includes a confirmed Apple Developer account, registered app identity, iOS bundle identifier, release build configuration, signing, App Store Connect record, support/privacy URLs, screenshots, age rating, privacy declarations, and device testing. Check SDK/dependency privacy manifests and export-compliance answers against the actual release binary.

Apple requires a privacy-policy link in the app and its store metadata. Kids Category purchases and external links need the appropriate gated area; the current optional accidental-tap gate is not itself proof of compliance. These are release review items rather than completed features. See [Apple's App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/).

Expo's current docs call the cloud services **Expo Build** and **Expo Submit**; older project discussions call them EAS. The CLI and `eas.json` retain their names. Cloud submission can run from Windows. Follow the [current Expo iOS submission guide](https://docs.expo.dev/submit/ios/) when configuring the release.

For orientation, the eventual build/upload commands will resemble:

```powershell
npx eas-cli@latest build --platform ios --profile production
npx eas-cli@latest submit --platform ios --profile production
```

These are future workflow examples, not commands already completed. They require the missing project/account configuration. Uploading a build for testing and choosing a public App Store release are separate steps.

### Proposed business model — not implemented

The recommendation discussed is a useful free app with a one-time full unlock inside the same listing. A suggested starting price experiment was US $9.99; no price or activity split has been validated or configured.

The proposal keeps Ripple Pond, Bubble Garden, Pocket Fidgets, My Voice, breaks, and accessibility/sensory settings free. The full unlock would add every current activity. Define the treatment of substantial future content before making a lifetime-access promise.

No ads, purchase library, entitlement verification, feature locks, or Restore Purchases screen currently exist. A future implementation needs caregiver-only purchase UI, localized store pricing, purchase/restore verification, pending/cancel/error handling, and offline treatment of previously verified ownership. Keep existing creations and profiles intact if an entitlement becomes unavailable.

Native in-app purchase libraries require a development build rather than Expo Go. A local Boolean switch is not a production purchase system. See [Expo's purchase guide](https://docs.expo.dev/guides/in-app-purchases/) and the more detailed proposal in `MONETIZATION.md`.

Advertising was considered but is not the preferred direction for this sensory experience. Any later advertising plan needs a fresh platform-policy and SDK-data review before integration.

## 18. Known limits and priorities

| Area | Current limit / next action |
| --- | --- |
| Native release | Configure and test a standalone build before calling the app store-ready. |
| Device evidence | Complete physical iPad performance, audio, accessibility, and media tests. |
| iPad vibration | No built-in vibration support in the implemented path; do not advertise it as an iPad feature. |
| Data portability | No full-Haven backup/import or automatic transfer from Expo Go. |
| Data protection | Local AsyncStorage is not encrypted account storage or a backup service. |
| Unsaved creations | Live scenes and unsaved drawings are not durable across leaving/reloading. |
| Monetization | Planning only; all current activities are available. |
| Public privacy materials | Prepare and link a policy that matches the actual binary and SDK behavior. |
| Compatibility | Recheck availability of SDK 58-compatible Expo Go and release-tool requirements before installation/submission. |
| Accessibility | Implemented accommodations require VoiceOver, focus, large-text, and device acceptance. |

Recommended order: stabilize this feature set, complete native release setup, run a focused family TestFlight beta, resolve observed issues, and then submit the public release. Larger content additions can follow a stable first release.

## 19. Related files and references

### Local project documents

- [README.md](README.md): current feature summary and quick-start instructions.
- [VERIFICATION.md](VERIFICATION.md): recorded checks and physical-device acceptance list.
- [MONETIZATION.md](MONETIZATION.md): proposed free/full-unlock business model.
- [AUDIO_CREDITS.md](AUDIO_CREDITS.md): recording authors, licenses, edits, and regeneration.
- [AGENTS.md](AGENTS.md): repository rules for implementation work.
- [Current source archive](releases/Little-Haven-Build-008.3.zip).
- [Material-selector preview](releases/previews/build0083-materials.png).
- [Drawing-tools preview](releases/previews/build0083-drawing-tools.png).
- [Dark tools preview](releases/previews/build0083-dark-tools.png).

### Official technical references

External release guidance was checked for this guide on December 9, 2026. Store and service requirements can change; use the current linked documentation at release time.

- [Expo SDK 58 reference](https://docs.expo.dev/versions/v58.0.0/).
- [Expo documentation index and corrections](https://docs.expo.dev/llms.txt).
- [Expo Router introduction](https://docs.expo.dev/router/introduction/).
- [Expo iOS submission](https://docs.expo.dev/submit/ios/).
- [Expo native in-app purchases](https://docs.expo.dev/guides/in-app-purchases/).
- [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/).
- [Apple haptic hardware preparation](https://developer.apple.com/documentation/corehaptics/preparing-your-app-to-play-haptics).

This guide is a snapshot of Build 008.3. Update it when feature behavior, storage formats, dependencies, verification results, or release status change.
