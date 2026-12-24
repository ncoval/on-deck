# On Deck

**A meeting reminder for the Mac that you can't miss, and that never takes over your screen.**

On Deck is a small menu bar app that reads your Google Calendar and drops a card down from the top of your screen before each meeting. The card shows a live countdown, who's coming and where you're joining, and it has a one-click **Join** button. Two minutes before the start, a soft bell loops until you act or the meeting begins. Once the meeting has started, the card turns red.

The card is persistent, not invasive. It covers a strip at the top of your screen and doesn't take your keyboard focus, so everything else stays visible and usable. You see what's coming up and can finish what you're doing before you hop on.

It's free, open source, and runs entirely on your Mac. There's no server, no account and no tracking. It talks only to Google, using read-only access that you grant.

![A Mac screen with the On Deck bell in the menu bar, labeled "Lives in your menu bar", and an On Deck reminder card below it: "Starts in 2:00 · Google Meet", Q1 roadmap review, attendees, and Join, Snooze and Dismiss buttons, with a second meeting stacked below as a one-line strip](docs/images/reminder-stack.png)

<p align="center"><img src="docs/images/reminder-late.png" width="49%" alt="The same card turned red: Started 3 min ago, with a progress bar over the meeting time"></p>
<p align="center"><em>Two minutes out, with a second meeting stacked below (top), and the card once the meeting has started (bottom). Shown in the <a href="https://ncoval.github.io/on-deck/">website demo</a>, which recreates the app's card with sample meetings. Try it there, with sound.</em></p>

### It lives in your menu bar

On Deck has no window and no Dock icon. It's a bell in your menu bar. Click it to see what's coming up, pick which calendars to watch, and set the alarm and the hours you want alerts. The cards are the only other thing it ever shows.

<p align="center">
  <img src="docs/images/menu-upcoming.png" width="45%" alt="The On Deck menu open under the menu bar bell: Coming up for the next 3 days grouped by day, each meeting with its time, calendar color, repeat icon, reminder time and an alert checkbox, followed by the settings">
  &nbsp;
  <img src="docs/images/menu-calendars.png" width="45%" alt="The same menu showing 24 hours, with the Calendars section expanded: My calendars and Shared with me checkbox lists, and a free/busy-only calendar greyed out">
</p>
<p align="center"><em>Left: the next 3 days, with alerts turned off for one repeating meeting. Right: the next 24 hours, with the calendar picker open. Recreated in the <a href="https://ncoval.github.io/on-deck/">website demo</a> with sample calendars (click the bell there).</em></p>

---

## Why it exists

Calendar notifications are built to be dismissed. They're a small grey banner in the corner that disappears after a few seconds and looks like every other notification. When you're deep in work, you swipe it away without reading it. Ten minutes later you're the person everyone is waiting for.

The usual fixes don't work well either:

- **More notifications** (1 day, 1 hour, 10 minutes, 5 minutes) teach you to ignore all of them.
- **A phone alarm** has no idea which meeting it is, where the link is, or whether the meeting moved.
- **Keeping the calendar open** in a tab works until you go full screen.
- **Full-screen reminders**, the approach most alternatives take, go too far the other way. They cover everything you're working on the moment they fire, so you can't finish the sentence, send the message or save the file before you go.

On Deck sits in between, and that's the reason it exists. It shows **one reminder per meeting** that you can't overlook, that **stays until you deal with it**, that **never takes over your screen**, and that **gets more urgent as the start time gets closer**:

1. **Early heads-up.** At your normal reminder time (from Google Calendar), a card slides down over whatever you're doing, including full-screen apps, on every desktop.
2. **Last call.** At 2 minutes before the start, a gentle bell starts looping. It's loud enough to pull you out of focus, but soft enough that you won't jump. On Deck can raise your Mac's volume for it (and unmute) if you left the Mac quiet.
3. **You're late.** At the start time the card turns red, and a pulsing "Started 3 min ago" badge and a progress bar show how far into the meeting it is.

At every stage the next action is one click away: **Join**, **Call**, **Snooze** or **Dismiss**.

## Who it's for

People whose day is a stack of video calls and who do focused work in between: managers, consultants, salespeople, engineers, founders. It's for anyone who has ever said "sorry, I lost track of time" at the start of a call.

---

## Features

### The reminder card
- **Drops in from the top center** of the screen with a slow, smooth animation. It floats above full-screen apps and appears on every Space, but it never steals keyboard focus from what you're typing.
- **Live countdown** ("Starts in 12:34") that updates every second.
- **Names the platform**: "Join Google Meet", "Join Zoom", "Join Microsoft Teams", Webex, GoTo Meeting, Whereby, Slack huddles, Amazon Chime, BlueJeans, FaceTime, or the link's website for anything else.
- **One-click Join.** Zoom and Teams links open straight in their desktop apps when installed. Everything else opens in your browser. Clicking Join also closes the card, and tucks away any other open reminders so you can join in peace: each comes back at its own 2-minute mark (or at its start, if that mark has passed).
- **Phone dial-in.** When an invite has a dial-in number (from the conference data, the location or the invite text), a chip and a **Call** button hand it to the Phone app with the PIN already appended, and copy it to the clipboard.
- **Who's coming.** Attendees appear with initials avatars, organizer first and in bold. With more than five people the list goes to two columns. Long lists scroll, with a fade and a "Scroll for N more" hint so you can see there's more.
- **Invite notes.** The card shows a clean snippet of the description, with the Zoom/Teams/Meet boilerplate removed. **Show details** expands the full invite, and its links are clickable.
- **Open in Google Calendar** button with the date on it, which opens the right Google account if you're signed in to several.
- **Times at a glance**: start and end time, meeting length, and a progress bar once the meeting is under way.
- **Turns red** when the meeting starts, with a pulsing "Started X min ago" badge.

### The alarm
- **Loops from 2 minutes before the start until the start**, then stops on its own.
- **"Play 2-minute alarm" checkbox** on each card, on by default. If you dismiss the early card with the box checked, the card comes back at 2 minutes with the alarm. Uncheck it first to close the reminder for good.
- **Raise Mac volume when the alarm starts**, optional and on by default: it ramps up gradually to a target you choose (default 75%) over a time you choose (10 s to 2 min), unmutes if needed, and never lowers a volume that's already higher. **Put my volume back afterwards** restores your earlier level, unless you changed it yourself while the alarm was ringing.
- **Alarm volume** slider with a preview button.
- **Stop alarm** button in the menu as an emergency off switch.
- **Choose the sound** under **Alarm sound** in the menu. Five tones are built in: Soft bell (the default), Minimal ringtone, Fairy dust, Tritone chime and Airport call. Every tone has a play button, so you can hear it before you choose it.
- **Add your own tones** by dropping audio files (MP3, M4A, WAV, AIFF, CAF or AAC) into `~/Library/Application Support/OnDeck/Tones/`. The folder is watched, so new files show up in the picker right away, with no restart and no rebuild. The menu also has **Add tone…**, **Open tones folder**, and a **Get more free tones** link to [Pixabay's free sound effects](https://pixabay.com/sound-effects/search/chime/). Downloaded file names are tidied up for the list ("dragon-studio-minimalist-ringtone-450452.mp3" shows as "Dragon studio minimalist ringtone"). To rename a tone, rename its file.
- **Every tone rings the same way.** On Deck trims the silence at the start of a file, so the sound begins the moment the alarm does, and evens out loudness, so a quiet tone and a loud one ring at about the same level.

### Snooze and dismiss
- **Snooze** until 2, 5 or 10 minutes before the start. Choices that have already passed are hidden, and the button greys out when none are left.
- **Dismiss** closes the card. When several cards are open, the ▾ next to it offers **Dismiss all**.
- Dismissals are remembered, so a relaunch doesn't bring old cards back.

### Several meetings at once
- **Stacked cards**: the newest meeting gets the full card on top, and the others shrink to one-line summaries below it, each with its own Join and ✕. Click a summary to bring it to the top at full size.

### Your calendars
- **Google sign-in** through your browser, using your own Google Cloud OAuth client. On Deck asks for read-only access to your events and calendar list.
- **Calendar picker**: choose any of your own calendars and any calendars **shared with you**. Free/busy-only calendars are shown but can't be selected, because they have no meeting details.
- **Smart merging**: a meeting that shows up on several calendars gets one reminder. On Deck prefers the copy from your own calendar, because it has your RSVP and reminder settings.
- **Skips what isn't a meeting**: all-day events, events you declined, cancelled events, and Focus time, Out of office, Working location and birthday blocks. You can also turn on "Only meetings with other people or a link".
- **Reminder timing** comes from each event's own Google Calendar popup reminder (the earliest one if there are several), or the calendar's default. If there's none, it's 15 minutes before. Reminders are capped at 60 minutes, so a "1 day before" reminder doesn't sit on your screen all day.

### The menu bar window
- **Coming up**: your next meetings for **24 hours / 3 days / Week**, grouped by day, each with its calendar color, a repeat icon for recurring events, and when its reminder will fire.
- **Per-event alert checkbox**: untick a meeting to silence it. For a repeating meeting, unticking silences the whole series.
- **Alert hours**: only alert on chosen days and times (default Monday to Friday, 8 AM to 6 PM). Meetings outside those hours are dimmed in the list.
- **Test reminder**: shows a fake meeting that starts in 2 min 15 s, so you can see the whole flow (card, then alarm, then red) in under three minutes.
- **Open at login.**

### Reliable by design
- **Recomputed every second.** The app doesn't schedule one-off timers that can be lost. Once a second it works out from scratch which cards should be up and whether the alarm should ring. That's why it recovers on its own after sleep, a clock change, a moved meeting or a relaunch.
- **Keeps the Mac awake** while a reminder is pending, so the alarm can sound even if you've stepped away. (With the lid closed the Mac sleeps anyway; that's a macOS limit.)
- **Survives a locked screen.** The sound plays, and the card is still there when you unlock.
- **Works offline** from the last calendar it fetched.
- **One copy at a time.** Opening a new build quits the old one, so two alarms can never play at once.

---

## Install

You need a Mac on macOS 14 (Sonoma) or later and about 15 minutes, most of which is a one-time Google step. Full Xcode is **not** required.

```bash
xcode-select --install          # Apple's free command line tools, once
git clone https://github.com/ncoval/on-deck.git
cd on-deck
bash build.sh --install         # builds, copies to /Applications, opens it
```

Then follow **[SETUP.md](SETUP.md)** to create your own Google OAuth client (free; only you use it) and paste its ID and secret into `OnDeck/Config.swift`. That file is gitignored. The first build creates it from `templates/Config.example.swift`.

You can try the app before setting up Google. Build it, click the bell in the menu bar, and press **Test reminder**.

**Prefer to have an AI agent do it?** Point Claude Code, Codex, Cursor or a similar coding agent at this repository and say *"Install On Deck for me."* [AGENTS.md](AGENTS.md) walks the agent through the install, the Google setup (it'll pause for the parts only you can click) and common customizations.

## Customize it

On Deck is intentionally small (about 3,500 lines of Swift, no dependencies), so it's easy to make it yours:

| Want to change… | Where |
|---|---|
| Default reminder time, 60-minute cap, alarm lead time (2 min), sync interval | `OnDeck/Config.swift` |
| The sounds | Drop files in `~/Library/Application Support/OnDeck/Tones/` (no rebuild), or change the built-in set in `OnDeck/Tones/` (the file name is the name in the picker) |
| Which events are skipped | `CalendarAPI.makeMeeting` |
| Video platforms and link detection | `Meeting.swift` (`MeetingLinkFinder`, `hostPlatform`) |
| The card's look | `ReminderView.swift` |
| Snooze choices | `SnoozeOption` in `ReminderEngine.swift` |

Most settings (volume ramp, alert hours, calendars, alarm volume) don't need code. They're in the bell menu.

## How it works

```
 Google Calendar API ──► CalendarAPI ──► [Meeting] ──► ReminderEngine (tick every 1 s)
        ▲                                                 │            │          │
   GoogleAuth (OAuth + PKCE,                     ReminderPanelController  ChimePlayer  VolumeRamp
   refresh token in Keychain)                    + ReminderView (cards)   (alarm)      (osascript)
                                                          ▲
                                         MenuContentView (bell menu, settings)
```

| File | Role |
|---|---|
| `OnDeckApp.swift` | Entry point: menu bar icon, single-instance check, default settings |
| `GoogleAuth.swift` | Browser sign-in with a loopback redirect and PKCE; Keychain storage |
| `CalendarAPI.swift` | Reads calendars and events; decides what counts as a meeting; picks reminder times, links and dial-ins |
| `Meeting.swift` | The `Meeting` model; platform detection; link and phone finders; opening Zoom/Teams natively; cleaning invite HTML |
| `ReminderEngine.swift` | The once-a-second decision loop: cards, stacking, snooze, dismiss, alarm, stay-awake |
| `ReminderPanelController.swift` | The floating, non-activating window and its animations |
| `ReminderView.swift` | The card, in SwiftUI |
| `ChimePlayer.swift` | Gapless looping alarm through AVAudioEngine |
| `VolumeRamp.swift` | Gradual volume raise and restore |
| `AlertHours.swift` | Days and hours when reminders may fire |
| `MenuContentView.swift` | The bell menu |
| `Config.swift` | Your OAuth client and behaviour knobs (gitignored) |

A few design choices worth knowing:

- **No Xcode, no dependencies.** `build.sh` compiles everything with `swiftc` from Apple's Command Line Tools. The Command Line Tools don't include the SwiftUI macro plugin, so the code uses `ObservableObject` and `@Published` instead of `@State`, `@Observable` or `#Preview`. An optional `OnDeck.xcodeproj` is included if you'd rather use Xcode.
- **Privacy.** Only read-only Google scopes. The refresh token lives in your login Keychain. Nothing is sent anywhere except Google.
- **Ad-hoc signing.** Builds are signed locally, not with an Apple Developer ID, so macOS asks once after each rebuild whether On Deck can use its Keychain item. Click **Always Allow**. On first launch you may also need **System Settings → Privacy & Security → Open Anyway**.
- **Self-test.** `open -a "On Deck" --args --test-stack` shows two test cards, logs their positions (`log show --predicate 'eventMessage CONTAINS "OnDeck stack"'`) and dismisses them before any alarm. It's useful when changing the stacking layout.

## Limitations

- Google Calendar only (no iCloud, Outlook or Exchange yet).
- macOS only.
- A closed lid or a sleeping Mac can't play anything.
- You need your own Google Cloud OAuth client. There's no shared, Google-verified client.

## Version history

See [CHANGELOG.md](CHANGELOG.md). On Deck went from idea to daily driver in a few days of rapid iteration, mostly by voice notes after real meetings, such as "the time text is too small" or "make that a slider". The changelog records that path.

## How it was built

On Deck was designed and built by [@ncoval](https://github.com/ncoval) working with Claude (Anthropic's AI) as a pair programmer: Nick set the product direction and tested each build on his own calendar, and Claude wrote and compiled the code. It's shared as an example of what one person and an AI agent can build together in a short time.

## Credits

- The bundled alarm tones in `OnDeck/Tones/` are from [Pixabay](https://pixabay.com/sound-effects/) and are used under the [Pixabay Content License](https://pixabay.com/service/license-summary/), not the MIT license below. If you redistribute On Deck, keep them bundled with the app or replace them with your own sounds. Soft bell: "Soft Bell Air" by gigidelaromusic. Minimal ringtone: by Dragon Studio. Fairy dust: "Fairy Dust Magical Chime" by emand_edroff. Tritone chime: "A320 tritone chime" from freesound_community. Airport call: "Airport announcement call chime" by GraceSoundProductions.

## License

The source code is under the [MIT License](LICENSE).
