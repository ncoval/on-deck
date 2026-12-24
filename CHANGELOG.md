# Changelog

All notable changes to On Deck. The version numbers before 1.0.0 were assigned after the fact: during development the app was rebuilt many times a day without tagged releases. This history was put together from the build-and-test log of each round, so dates are exact but grouping is approximate. Git history starts at 1.0.0.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.2.0] - 2026-12-24

### Added
- **Choose your alarm sound.** A new **Alarm sound** section in the menu lists five built-in tones (Soft bell, Minimal ringtone, Fairy dust, Tritone chime, Airport call) and any of your own, each with a play button to preview it before you choose it.
- Previews play the whole tone once (the play button next to Alarm volume also rings for one full pass). The tone list shows five at a time and scrolls past that.
- **Tones folder.** Drop audio files into `~/Library/Application Support/OnDeck/Tones/` and they appear in the picker right away; the folder is watched, so there's no restart. **Add tone…**, **Open tones folder** and a **Get more free tones** link (Pixabay) sit under the list.

### Changed
- Every tone has the silence at its start trimmed and its loudness evened out, so the alarm starts at once and different tones ring at about the same level. The default bell is now about 2 dB louder as a result.
- The bundled sound moved from `OnDeck/chime.mp3` to `OnDeck/Tones/Soft bell.mp3`. An old custom `chime.*` file in Application Support still works and is listed as "My chime".

## [1.1.0] - 2026-12-21

### Changed
- **Join clears the way.** Joining one meeting now also hides the other open reminders, so nothing rings over your call. Each comes back at its own 2-minute mark with the bell; one already inside its last 2 minutes comes back quietly at its start time; one that has already started is closed. (Asked for: "If I click Join for one of them, does that dismiss all the reminders on my screen?")

### Added
- Website at [ncoval.github.io/on-deck](https://ncoval.github.io/on-deck/) with a live demo of the card, the real bell (ramping up from silence over 10 seconds, with a menu-bar volume slider), a join animation, and a copyable install prompt for AI agents.

## [1.0.0] - 2026-12-21

First public release.

### Added
- README covering the product, the problem it solves and every feature, plus this changelog.
- `AGENTS.md` so an AI coding agent can install and customize On Deck for someone.
- File headers and doc comments throughout the source. No behaviour changed.
- `templates/Config.example.swift`. On the first build, `build.sh` copies it to `OnDeck/Config.swift`, and that file is now gitignored, so Google credentials can't be committed.
- MIT license.

### Changed
- SETUP.md now asks for both read-only scopes the app uses (`calendar.events.readonly` and `calendar.calendarlist.readonly`) and reflects the calendar picker.

## [0.7.0] - 2026-12-20

### Added
- **Stacked reminder cards.** When several meetings are pending, the newest gets the full card on top and the others shrink to one-line summaries below it, each with Join and ✕. Click a summary to bring it to the top.
- **Dismiss all.** Dismiss is now a split button whose ▾ offers "Dismiss all" when more than one card is open. It's drawn as a single pill.
- A `--test-stack` launch flag that shows two test cards, logs their frames, and dismisses them before any alarm, so the stack layout can be checked without clicking.

### Fixed
- The second stacked card could land on top of the first one, because the card's height was read from its live window (which can report 0) instead of its content. Cards are now measured with a hidden copy of the view, and the stack is re-laid out every second. Confirmed with the self-test: the second card now sits 12 pt below the first.
- Self-test log lines were redacted as `<private>` by macOS. They now use a public `Logger` message.

## [0.6.0] - 2026-12-20

### Added
- **Alert hours.** Only alert on chosen days and times. The default is Monday to Friday, 8 AM to 6 PM, judged by each meeting's start time. Overnight windows work too.
- **24 hours / 3 days / Week** switch for the "Coming up" list, which now scrolls inside a fixed height and is grouped by day (TODAY, TOMORROW, …). Calendar data is read 7 days ahead.
- **Per-event alert checkbox** in the list. Unticking a repeating meeting silences the whole series.
- A calendar color dot and a repeat icon for each event in the list.

### Changed
- Events that belong to a calendar you've unticked are hidden, even when they also appear on a calendar you watch (for example, your main calendar).

## [0.5.1] - 2026-12-18

### Fixed
- **The alarm could keep playing after Dismiss** and could seem to start early. Volume changes ran as in-process AppleScript on the main thread, which could re-enter the run loop and restart the alarm right after Dismiss. They now run through `/usr/bin/osascript` on a background queue, and a stopped ramp cancels at its next step.
- `ChimePlayer.stop()` now always stops the audio hardware, even if its internal flag was out of step.
- Only one copy of On Deck can run at a time. A newly opened build quits any older copy, so two alarms can't overlap after a reinstall.

### Added
- A red **Stop alarm** button in the menu while the alarm is ringing, as an emergency off switch.

## [0.5.0] - 2026-12-18

### Added
- **Raise Mac volume when the alarm starts.** A gradual ramp up to a target you choose (default 75%) over a time you choose, unmuting if needed and never lowering a volume that's already higher. **Put my volume back afterwards** restores your earlier level unless you changed it yourself while the alarm was ringing.
- Join detection for Slack huddles, GoTo Meeting and Whereby links.

### Changed
- The ramp time went from a fine slider (0 to 60 s), to a preset menu, to the final slider from 10 seconds to 2 minutes in 5-second steps, with a short label ("45s", "1m 30s") that never truncates.

## [0.4.0] - 2026-12-18

### Added
- A **progress bar** above the start and end times once a meeting has started.
- A **Google Calendar button** before the title (a small calendar page showing the date) that opens the event in the right Google account.
- A **phone dial-in** chip and a **Call** button. The number comes from the conference data, the location, or a dial-in in the invite text, and is handed to the Phone app with the PIN appended and copied to the clipboard.
- The meeting length shown next to the time range.

### Changed
- Snooze greys out instead of disappearing once it's too late to snooze.
- The start and end time is back to its original large size (17 pt semibold). The duration moved to its own line instead of shrinking the time to fit.

## [0.3.0] - 2026-12-18

### Added
- A **calendar picker** in the menu: choose any of your own calendars and any calendars shared with you. Free/busy-only calendars are listed but disabled.
- One reminder per meeting even when it's on several calendars. The copy from your own calendar wins.
- A label with the calendar name and color on cards from calendars other than your main one.

## [0.2.0] - 2026-12-18

### Added
- A **"Play 2-minute alarm" checkbox** on each card, checked by default. Dismissing an early card with it checked brings the card back at 2 minutes with the alarm. Unchecking it makes Dismiss final.
- **Participants** in the card's right column, organizer first, with initials avatars, two columns for larger meetings, and scrolling for long lists.
- A bottom fade and a "Scroll for N more" hint, so you can tell the attendee list scrolls without hovering over it.
- "Show details" to expand the full invite text, with clickable links.

### Changed
- The Join button always names the platform ("Join Google Meet", "Join on example.com").
- The countdown is live and updates every second.

### Fixed
- Builds with only Apple's Command Line Tools on the newest macOS SDK. `@State` is a macro there, and the Command Line Tools lack the plugin for it, so view state uses `ObservableObject` and `@Published` instead.

## [0.1.0] - 2026-12-18

The first working version.

### Added
- A menu bar app (no Dock icon) built with SwiftUI and AppKit, compiled by a single `build.sh` with no Xcode and no dependencies.
- Google sign-in in the browser with PKCE and a loopback redirect, read-only calendar scope, and the refresh token stored in the Keychain.
- A reminder card that drops in slowly at the top center of the screen at each event's Google Calendar popup reminder time. The default is 15 minutes when an event has none, and reminders are capped at 60 minutes. The card floats over full-screen apps and appears on every desktop.
- A soft bell (bundled `chime.mp3`) that loops from 2 minutes before the start until the start. A custom sound can be placed in Application Support.
- A red "STARTED · X MIN AGO" state once the meeting begins.
- **Join** (Zoom and Teams open in their apps, Meet opens in the browser), **Snooze** (2, 5 or 10 minutes before) and **Dismiss**.
- Automatic skipping of all-day, declined and cancelled events, and Focus time, Out of office and Working location blocks.
- Keeps the Mac from idle-sleeping while a reminder is pending, and the sound plays on a locked screen.
- **Test reminder** (a fake meeting starting in 2 min 15 s), **Open at login**, alarm volume, and "Only meetings with other people or a link".
