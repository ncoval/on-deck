# On Deck: setup

On Deck is a menu bar app. It reads your Google Calendar and drops a reminder card in from the top of the screen before each meeting. At 2 minutes before, it loops your soft bell sound until the meeting starts.

You only need to do this setup once. It takes about 15 minutes, and most of that is the Google step.

---

## 1. Install Apple's build tools (5 minutes)

Full Xcode is **not** needed. Open Terminal and run:

```
xcode-select --install
```

Click **Install** in the window that appears. If it says the tools are already installed, you're done with this step.

## 2. Create your own Google sign-in for the app (10 minutes)

Google only lets an app read your calendar if it has its own "OAuth client". You make one in your Google account. It's free, and only you will use it.

1. Go to [Google Cloud Console](https://console.cloud.google.com) and sign in with the Google account that has your work calendar.
2. At the top, open the project picker, click **New project**, name it `On Deck`, and click **Create**. Make sure it's selected afterwards.
3. Turn on the Calendar API: search the top bar for **Google Calendar API**, open it, and click **Enable**.
4. Set up the consent screen: in the left menu go to **APIs & Services → OAuth consent screen** (on newer consoles this is called **Google Auth Platform**). Click **Get started**.
   - App name: `On Deck`. Support email: your email.
   - **Audience:**
     - If your calendar is on a **Google Workspace** account (a company domain), choose **Internal**. This is the best choice: no warnings, and sign-in never expires.
     - If it's a personal **@gmail.com** account, choose **External**. Then, under **Audience**, add yourself as a **Test user**. Note: while the app is in "Testing", Google signs you out every 7 days. To avoid that, click **Publish app** on the Audience page. Google will then show an "unverified app" warning when you sign in; click **Advanced → Go to On Deck** to continue. This is safe because the app is yours.
   - Finish and click **Create**.
5. Under **Data access** (or **Scopes**), click **Add or remove scopes**, search for and tick `calendar.events.readonly` and `calendar.calendarlist.readonly`, then **Save**. (On Deck only ever reads; it can't change your calendar.)
6. Under **Clients** (or **Credentials → Create credentials → OAuth client ID**):
   - Application type: **Desktop app**
   - Name: `On Deck Mac`
   - Click **Create**. Copy the **Client ID** and **Client secret**.
7. Create your private config file from the template (or just run `bash build.sh` once and it creates it for you):

   ```
   cp templates/Config.example.swift OnDeck/Config.swift
   ```

   Open `OnDeck/Config.swift` in any text editor and paste them in place of the `PASTE_…` placeholders:

```swift
static let googleClientID = "1234567890-abc123.apps.googleusercontent.com"
static let googleClientSecret = "GOCSPX-..."
```

(Google calls this a "secret", but for a desktop app it isn't really one. It only works together with your Google login, so it's fine for it to live in this file on your Mac. Just don't post it publicly. `OnDeck/Config.swift` is in `.gitignore`, so git never picks it up.)

## 3. Build and install

In Terminal, go to the project folder (the one with `build.sh`) and run:

```
bash build.sh --install
```

This builds `On Deck.app`, copies it to **/Applications**, and opens it. A bell icon appears in your menu bar.

- The first time you open it, macOS may say it's from an unidentified developer. If it does, go to **System Settings → Privacy & Security** and click **Open Anyway**.
- Each time you rebuild, macOS may ask whether On Deck can use its saved Google sign-in from your keychain. Click **Always Allow**.

## 4. Sign in and try it

1. Click the bell in the menu bar, then **Sign in with Google**. Your browser opens. Choose your account and allow calendar access. When the page says "On Deck is connected", go back to your Mac.
2. Your next meetings show up in the menu.
3. Click **Test reminder** to see a fake meeting that starts in 2 min 15 s. The card drops in right away. The bell sound starts 15 seconds later. The card turns red when the fake meeting "starts".
4. Turn on **Open at login** so it's always running.

---

## How it behaves

| Situation | What happens |
|---|---|
| Reminder time | Uses the event's Google Calendar popup reminder (the earliest one if there are several). If there's none, it uses 15 min before. It's capped at 60 min so a "1 day before" reminder doesn't sit on screen all day. |
| The card | Drops in slowly at the top center. It stays until you act on it, and it floats over full-screen apps and appears on every desktop. Several meetings stack. |
| **Join** | Zoom and Teams links open in their apps. Google Meet opens in your browser, because Meet has no Mac app. Clicking Join also closes the reminder. Other open reminders hide and come back at their own 2-minute mark (or at their start time, without the bell, if that mark has passed); ones already started are closed. |
| **Snooze** | Clicking it snoozes until 2 min before. The arrow offers 5 or 10 min before. Options that have already passed are hidden. |
| **Play 2-minute alarm** checkbox | Checked by default. If you leave it checked and click **Dismiss** early, the card hides and comes back at 2 min before with the sound. Uncheck it, then Dismiss, to close the reminder for good. |
| **Dismiss** after the 2-minute mark | Closes the reminder for good and stops the sound. |
| 2 min before | Your soft bell loops until the start time, then stops. |
| Meeting has started | The card turns red with a pulsing **STARTED · X MIN AGO** badge. You can still Join or Dismiss. |
| Screen locked | The sound still plays as long as the Mac is awake. When you unlock, the card is still there. While a reminder is waiting, On Deck stops the Mac from going to sleep on its own. |
| Lid closed / Mac asleep | Nothing can play. That's a macOS limit. |
| Skipped automatically | All-day events, events you declined, cancelled events, and Focus time, Out of office and Working location blocks. |

**Changing the sound:** open **Alarm sound** in the menu, press a tone's play button to hear it, and click its name to choose it. To add your own, drop audio files (MP3, M4A, WAV, AIFF, CAF or AAC) into `~/Library/Application Support/OnDeck/Tones/`, or use **Add tone…**. They appear in the list straight away, with no restart. **Open tones folder** takes you there, and **Get more free tones** opens [Pixabay's free sound effects](https://pixabay.com/sound-effects/search/chime/). A `chime.*` file left in `~/Library/Application Support/OnDeck/` by an older version shows up as "My chime". To change the built-in set, edit `OnDeck/Tones/` and run `bash build.sh --install` again.

**Which calendars:** by default only your main calendar. Open **Calendars** in the menu to tick others, including calendars shared with you.

## Using Xcode instead (optional)

If you install Xcode 16 or later, you can open `OnDeck.xcodeproj` and press **⌘R**. The build script above does the same thing without Xcode.

## Files

```
on-deck/
  README.md                what On Deck is and why it exists
  CHANGELOG.md             version history
  AGENTS.md                instructions for AI coding agents installing or customizing it
  build.sh                 builds On Deck.app with the Command Line Tools
  SETUP.md                 this file
  OnDeck.xcodeproj         optional Xcode project
  OnDeck/
    Config.swift           your Google client ID/secret + behaviour knobs (gitignored; made from templates/)
    OnDeckApp.swift        app entry, menu bar icon
    MenuContentView.swift  the menu bar window
    GoogleAuth.swift       Google sign-in (browser + PKCE), Keychain storage
    CalendarAPI.swift      reads events, reminder times, meeting links
    Meeting.swift          meeting model, Zoom/Teams/Meet link detection and opening
    ReminderEngine.swift   once-a-second scheduler: cards, snooze, dismiss, alarm
    ReminderPanelController.swift  the floating window and drop-in animation
    ReminderView.swift     the card's look
    ChimePlayer.swift      loops the alarm sound (trims silence, evens out loudness)
    Tones.swift            the tone list, the watched tones folder, previews
    VolumeRamp.swift       raises the Mac's volume when the alarm starts, restores it after
    AlertHours.swift       only alert on chosen days and hours
    Keychain.swift         stores the Google refresh token
    Tones/                 the built-in alarm tones (from Pixabay)
  templates/
    Config.example.swift   copy to OnDeck/Config.swift
```
