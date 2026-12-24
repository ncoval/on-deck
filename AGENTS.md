# Instructions for AI coding agents

This file is for an AI agent (Claude Code, Codex, Cursor, or similar) asked to **install**, **set up** or **customize** On Deck for someone. Read [README.md](README.md) for what the app does and [SETUP.md](SETUP.md) for the human-facing setup steps.

## What you're working with

- A macOS menu bar app in Swift (SwiftUI + AppKit). It's about 3,500 lines and has no dependencies.
- It's built by `build.sh` with `swiftc` from Apple's Command Line Tools. **Full Xcode isn't needed.** Don't add a package manager or other build system.
- It needs macOS 14 or later.

## Install

1. Check for the toolchain with `xcode-select -p` and `swiftc --version`. If it's missing, run `xcode-select --install`. That opens a system dialog the **user** has to click through, so ask them to, and wait.
2. Clone the repository and `cd` into it.
3. Run `bash build.sh --install`. On the first run this creates `OnDeck/Config.swift` from `templates/Config.example.swift`, builds `build/On Deck.app`, copies it to `/Applications` and opens it. A bell appears in the menu bar.
4. The app works without Google: the user can click the bell and press **Test reminder** to see the full flow. Suggest this as a first check.

## Connect Google Calendar (the user has to take part)

Each user needs their own Google Cloud OAuth client. It's free, and only they use it. Steps 1 to 6 of [SETUP.md](SETUP.md), section 2, take place in the user's browser, in their Google account. Guide them through it, or drive their browser if you have browser tools and they agree. Either way, **let the user do the sign-in, the consent screens and anything involving their account security themselves.** In short:

- Create a project, enable the **Google Calendar API**, and configure the consent screen: **Internal** for Google Workspace, or **External** plus themselves as a test user (or publish the app) for @gmail.com.
- Add the scopes `calendar.events.readonly` and `calendar.calendarlist.readonly`.
- Create an OAuth client of type **Desktop app**.

When the user has the **Client ID** and **Client secret**:

- Ask them to paste both into `OnDeck/Config.swift`, or have them give you the values and write them in yourself, if they're comfortable with that.
- **Never commit, print, log or upload these values.** `OnDeck/Config.swift` is in `.gitignore`; keep it that way. If the user pastes them into a chat, mention that they may want to rotate the secret later.
- Rebuild with `bash build.sh --install`.

Then the user clicks the bell, then **Sign in with Google**, and finishes in the browser. Because builds are signed ad hoc, macOS may ask whether On Deck can use its Keychain item; the user should click **Always Allow**. The app waits on that prompt, so if it seems stuck right after a rebuild, ask the user to check for a dialog. On the first launch, macOS may also need **System Settings → Privacy & Security → Open Anyway**.

## Customize

Common requests and where to make them:

| Request | Change |
|---|---|
| "Remind me 10 minutes before by default" | `Config.defaultReminderMinutes` in `OnDeck/Config.swift` |
| "Start the alarm 1 minute before" | `Config.chimeLeadSeconds` |
| "Allow reminders more than an hour early" | `Config.maxReminderMinutes` |
| "Different sound" | Pick one under **Alarm sound** in the menu, or drop audio files into `~/Library/Application Support/OnDeck/Tones/` (they appear at once, no rebuild). Built-in tones live in `OnDeck/Tones/`; the file name is the display name |
| "Skip events whose title contains X" | Add a check in `CalendarAPI.makeMeeting` |
| "Recognize platform Y's links" | Add a regex to `MeetingLinkFinder.patterns` and a name to `Meeting.hostPlatform` in `Meeting.swift` |
| "Bigger, smaller or different-colored card" | `ReminderView.swift` (width is `ReminderPanelController.width`) |
| "Different snooze choices" | `SnoozeOption` in `ReminderEngine.swift` |

Settings in the bell menu don't need code: calendars, the alarm sound, alarm volume, the volume ramp, alert hours, the per-event mute and Open at login.

Note that `Config.swift` is gitignored, so knob changes made there stay on the user's machine. If you want to contribute a new default upstream, also change `templates/Config.example.swift`.

## Rules for code changes

- **Don't use SwiftUI macros**: no `@State`, `@Observable`, `@Entry` or `#Preview`. The Command Line Tools lack the macro plugin, so they fail to build. Use an `ObservableObject` with `@Published` properties instead (see `MenuState`, `HoverModel`). `@StateObject`, `@ObservedObject`, `@EnvironmentObject` and `@AppStorage` are fine.
- `ReminderEngine.tick()` runs every second and must stay cheap and idempotent. Change state in action methods and then call `tick()`, rather than scheduling one-off timers.
- Keep blocking work (such as `osascript` in `VolumeRamp`) off the main thread.
- After any change, run `bash build.sh` and fix all errors. The 4 Swift 6 warnings about `resumed` in `GoogleAuth.swift` are known and harmless.
- To check the stacking layout without clicking, run `open -a "On Deck" --args --test-stack`, then `log show --last 2m --predicate 'eventMessage CONTAINS "OnDeck stack"'`.
- Don't change the user's system volume or click **Test reminder** while testing unless they agree, because it rings an alarm.
- Run `pgrep -x OnDeck` at the end. Exactly one process should be running.
