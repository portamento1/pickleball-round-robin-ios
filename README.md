# Pickleball Round Robin

Court-side iOS app that builds a fair 10-round social doubles schedule from a player list of 4 to 40 people. The scheduler lives in a Foundation-only Swift package so it can be tested on Linux and dropped into the iOS target with zero third-party dependencies.

## Layout

```
Packages/RoundRobinCore/          Swift package (iOS 17+, macOS 14+, Linux)
  Sources/RoundRobinCore/
    RoundRobinScheduler.swift     Validated scheduler v2.0.0 (copied verbatim)
    Models.swift                  Player, Team, CourtMatch, Round, Schedule, …
    PlayerNameParser.swift        Name cleanup, duplicate checks, bulk paste
    RosterCapacity.swift          4–40 player cap helpers
    ScheduleService.swift         Maps players ↔ scheduler indices, 10 rounds
    ShareFormatter.swift          iMessage / SMS plain text
    LocalPersistence.swift        Atomic JSON in Application Support
  Tests/RoundRobinCoreTests/      Invariants, parser, share text, persistence, cap
PickleballRoundRobin/             SwiftUI iOS 17+ app
PickleballRoundRobin.xcodeproj    Open this in Xcode
project.yml                       XcodeGen spec (optional regenerate)
```

## Requirements

- Xcode 15+ with the iOS 17 SDK (to run the app)
- Swift 5.9+ (`swift test` works on macOS or Linux)
- No third-party packages

## Run the package tests

```bash
cd Packages/RoundRobinCore
swift test
```

The invariant suite covers `N = 4, 5, 6, 7, 8, 9, 10, 12, 13, 15, 16, 20, 24, 30, 35, 39, 40`: 10 rounds, `floor(N/4)` courts, `N % 4` byes, one appearance per player per round, `byeSpread <= 1`, and `consecutiveByes == 0`. `N = 41` throws the too-many-players error.

## Open the iOS app

1. Open `PickleballRoundRobin.xcodeproj` in Xcode.
2. Select the **PickleballRoundRobin** scheme and an iPhone simulator (iOS 17+).
3. Run.

The project already references the local `Packages/RoundRobinCore` package. No extra setup is required.

Optional: if you edit `project.yml`, regenerate the project with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
xcodegen generate
```

## Using the app on court

1. Add players one at a time, paste a list, or load a saved roster (maximum 40 players).
2. Tap **Generate 10-Round Schedule**.
3. Use **By Round** for court cards and the current-round marker, or **By Player** for each person’s 10-round card.
4. Share the current round or all 10 rounds as plain text.
5. **Next Round** advances the current-round marker. The session restores to that round after relaunch.

Names are trimmed, compared case- and accent-insensitively, and capped at 30 characters.

## TestFlight

1. Set your Development Team on the PickleballRoundRobin target.
2. Archive with the Release configuration.
3. Distribute through Organizer to App Store Connect / TestFlight.

Bundle identifier: `com.pickleball.RoundRobin`.
