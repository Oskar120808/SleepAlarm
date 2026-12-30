# How SleepAlarm should work

A native iPhone app for one person, not for the App Store. It uses a Fitbit Air's live heart rate to work out when you fall asleep, then sets an alarm a chosen number of hours after that.

## A night

1. There are two settings: sleep length (default 8 hours) and the latest time the alarm may ring (default 04:30). Both can be changed on the start screen every night, and the app remembers the last choice.
2. In bed you tap "Start night". That moment counts as your bedtime, and the app looks for the moment you fall asleep after it. The app checks that heart rate is arriving, alarms are allowed and the phone is charging, then sets an alarm for the latest time right away. Only a missing permission for alarms stops the night from starting. Everything else is a warning, because the alarm at the latest time works anyway.
3. It records heart rate with the phone locked and works out when you fell asleep.
4. It moves the alarm to sleep start + sleep length, never later than the latest time.
5. In the morning it shows the sleep start it found. You enter the one from Google Health, so the two can be compared. Google's graph [includes the time it took you to fall asleep](https://support.google.com/googlehealth/answer/14236712), so what counts is when its first awake part ends.

## The band

Other developers found the following, so it has to be checked on the real band:

- With "Share heart rate" and "Always visible" on in Google Health, it works like a chest strap: Bluetooth service 0x180D, characteristic 0x2A37, about one reading a second.
- It sends no RR intervals, so nothing may depend on heart rate variability. A reading of 0 means it's off the wrist.
- If sharing is off, subscribing succeeds but no data arrives. The app then says to turn sharing on.
- The band is already paired with the iPhone through Google Health, so the app tries `retrieveConnectedPeripherals(withServices:)` before scanning.
- Reference: [fitbit-air-mac findings](https://raw.githubusercontent.com/raphaelhauser/fitbit-air-mac/main/docs/FINDINGS.md)

## Alarm rules

- AlarmKit, alert only, so no widget extension is needed. The app asks for its permissions on first launch, while it's open.
- To move the alarm: schedule a new one with a new ID, confirm it's in `AlarmManager.shared.alarms`, then cancel the old one. One alarm must always be set during a night.
- AlarmKit alarms [can ring late](https://developer.apple.com/forums/thread/846063) when the phone has been asleep for hours. The heart rate stream keeps running until the alarm has rung, because it should keep waking the phone.
- If iOS refuses the new alarm, the old one stays. The app tries again after 10 seconds, and every 5 minutes after the third attempt.
- If the right time has already passed when the app finds out, the alarm moves to the next whole minute that's at least a minute away.
- If the alarm isn't ringing 10 seconds after it's due, the app plays a loud sound itself (audio background mode, `AVAudioSession` `.playback` with `.mixWithOthers`).
- If the alarm has been ringing for 2 minutes and nobody has stopped it, the app plays that sound too. iOS sometimes says that an alarm is ringing when it's silent.
- If the band disconnects, the data is unclear or sleep never seems to start, the latest alarm stays.
- Two alarms in the same minute [can silence each other](https://developer.apple.com/forums/thread/855535), also when one is from the Clock app. SleepAlarm can't see other alarms, so it has to say this.

Extra safety measures:

- If the band drops out, the app plays silent audio to stay awake until the band is back or the alarm has rung.
- Every minute the app checks that the alarm is still set.
- "Start night" warns when the media volume is too low for the backup sound.
- The backup sound comes with a notification that has a Stop button.

## Sleep detection

- Baseline: the median heart rate from minute 2 to minute 10 after "Start night". It's compared with the median of the latest nights (at least 3, at most 14, each at least 3 hours long). If it's 8% or more away from that, the usual one counts: far below it, sleep probably started during those minutes, and far above it, you probably weren't lying still yet.
- Asleep: the 5-minute median has been at least 8% below the baseline for 10 minutes. Sleep start is when those 10 minutes began.
- The median at any moment uses the 2.5 minutes before and after it, so the app notices about 13 minutes after you fell asleep.
- False start: if heart rate is back at the baseline (no more than 3% below it) for 5 minutes within half an hour of detection, the app returns to the latest alarm and keeps looking. Waking up later in the night changes nothing.
- Zeros and gaps are ignored. After a gap of more than 15 minutes, the 10 or 5 minutes start again.
- These numbers are guesses, so they live in [one config file](../SleepCore/Sources/SleepCore/Tuning.swift).

## Technical limits

- Swift and SwiftUI, iOS 26.0 or later, no third-party packages.
- Core Bluetooth with the `bluetooth-central` background mode and state restoration. The night's state is saved to disk in case iOS closes the app, and the app reminds you not to swipe it away.
- Nothing that needs special entitlements: no HealthKit, widgets, app groups or push.
- No server, account or analytics. Each night is saved as a CSV with heart rate and events that can be shared from the Files app. Those files are never committed.
- Sleep detection and alarm planning are in a Swift package without iOS frameworks. GitHub Actions unit tests it: asleep after 15 and 60 minutes, never asleep, false start, band removed, 10-minute dropout, midnight and a clock change.
- XcodeGen makes the project. It's built unsigned on a `macos-26` or newer runner, and the `.ipa` is attached to a GitHub Release.

## Milestones

Work stops after each one until it has been tested on the phone.

0. An empty app that builds and installs.
1. Live heart rate on screen, plus a test mode. With the phone locked for 30 minutes, it must keep recording, replace an alarm in the background, and ring on time in silent mode with a Focus on. The backup sound is tested too, then one full night with a normal alarm still on. If replacing the alarm in the background fails, work stops and the options are discussed.
2. The full app.
3. Detection tuned with the CSV files from the first week.
4. Optional: the band vibrates. The App Store app AirBuzz has a Shortcuts action called "Buzz My Air", so SleepAlarm sends a notification at wake-up time that a Shortcuts automation can react to. AirBuzz's code is all rights reserved and isn't copied.
