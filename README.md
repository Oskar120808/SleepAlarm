# SleepAlarm

An iPhone app that uses a Fitbit Air's live heart rate to work out when you fall asleep, then sets an alarm a chosen number of hours later. It never sets the alarm later than the latest time you pick.

This is a personal project. It isn't finished and isn't on the App Store, so don't rely on it to wake you up.

- [How it should work](docs/SPEC.md)
- [How to install it](docs/INSTALL.md)

## Progress

| Milestone | What it adds | State |
|---|---|---|
| 0 | An empty app that builds and installs | Done |
| 1 | Live heart rate and a test mode for alarms in the background | Quick test passed on the phone, the longer tests are still open |
| 2 | The full app | Waiting for tests on the phone |
| 3 | Sleep detection tuned with real nights | Not started |
| 4 | Optional: the band vibrates at wake-up time | Not started |

## How it's built

There's no Mac involved. GitHub Actions turns [project.yml](project.yml) into an Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen) and builds an unsigned `.ipa`. Pushing a tag such as `v0.1.0` publishes it as a release.

The app needs iOS 26 or later. It has no server, account or analytics. Recorded nights stay on the phone and are never part of this repository.

| Folder | What's in it |
|---|---|
| [SleepCore](SleepCore) | Works out when you fell asleep and what has to happen next. It doesn't know about iOS, so its tests can play a whole night in a moment. |
| [App](App) | Talks to iOS: Bluetooth, alarms, sound, files and the screens. |
| [UITests](UITests) | Runs the app in the simulator with a made-up band and real alarms. |

Numbers that may need tuning are all in [Tuning.swift](SleepCore/Sources/SleepCore/Tuning.swift).
