# Tava

A practice coach for drummers on iPhone, iPad and Mac. It plans today's session and leads
you through it with click, voice and notation. It logs what you practise and at what tempo.
You can also check in on how the day felt and what the weather was, and
see whether the hours add up to progress.

Native SwiftUI and SwiftData on iOS, iPadOS and macOS 26.1 or later. The journal lives on
the device and syncs through the owner's iCloud account. There is no server and no login.

What the app should do, story by story, is in [docs/stories.md](docs/stories.md). How it
plans a session, and what that rests on, is in [docs/coaching.md](docs/coaching.md).
The guided session is drawn in [design/](design/README.md), a FigCraft file.

## Build and run

Needs a Mac with Xcode 27 or later. There are no dependencies to install.

```sh
open Tava.xcodeproj        # then Run

# or from the command line
xcodebuild -project Tava.xcodeproj -scheme Tava \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

Run the tests:

```sh
xcodebuild -project Tava.xcodeproj -scheme Tava \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Launch with the argument `-demoData` to fill the app with 75 days of sample practice, kept in
memory only. Use `-demoDataLight` or `-demoDataDark` to also choose the appearance.
Tests and the demo are silent; add `-demoSound` to hear the demo.
Add `-startTab journal`, `library` or `insights` to open on that tab.
Add `-demoScreen metronome` or `-demoScreen session` to open the metronome, or a session with a
tempo, for screenshots.

## Release to TestFlight

```sh
ASC_KEY_ID=... ASC_ISSUER_ID=... bin/testflight        # iPhone and iPad
ASC_KEY_ID=... ASC_ISSUER_ID=... bin/testflight mac    # Mac
```

Run it on a Mac from a clean checkout of `main`, in a normal login session rather than over
SSH, with Xcode signed in to the team. The script header says what each part needs. The build
number is the commit count, so it rises with every release.

## Layout

| Folder | Holds |
| --- | --- |
| `Tava/Models` | The SwiftData models and the fixed lists (categories, weather, moods) |
| `Tava/Logic` | The session planner and player, the exercises, session timing, statistics, metronome, weather, reminder and export. No views |
| `Tava/Features` | One file per screen |
| `Tava/Support` | The design system (`DesignSystem.swift`), formatting, shared small views and the demo data |
| `TavaWidgets` | The widget extension: the Lock Screen and Dynamic Island session timer, and the Today widget |
| `Shared` | Types compiled into both the app and the widget extension |
| `TavaTests` | Unit tests for the logic |
| `Config` | `Info.plist` and entitlements for the app and the widget extension (iCloud, WeatherKit, push for sync, the shared app group), and export options |
| `bin` | `testflight`, the release script |

New files are picked up from these folders without editing the Xcode project.

## Things to know before changing the data model

- The store syncs with CloudKit, so every stored property needs a default or must be
  optional, relationships must be optional, and nothing can be unique.
- Once a version has shipped, a CloudKit schema can only grow. Add fields; don't rename or
  remove them.
- After changing a model, run a debug build once with `-initCloudKitSchema` on a simulator
  or device signed in to iCloud, then deploy the schema to production in the CloudKit
  Console. Without that, the new fields fail to sync in TestFlight and App Store builds.
- Two devices can each create a check-in for the same day before they sync. Code that reads
  check-ins takes the most recently changed one.

## History

Tava began as a Flutter app with a Supabase backend. That version ends at commit `c3d405e`.
