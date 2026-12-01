# Clock Out

A macOS menu bar app (SwiftUI, macOS 14+) for planning your day, ticking tasks, tracking app time while you're
clocked in, and closing the day properly at 17:00.

Everything stays on your Mac: plain JSON files in `~/Library/Application Support/ClockOut/`. No cloud, no accounts.
Nothing leaves the Mac unless you add an Anthropic API key for the optional coaching note (details below).

---

## 1. Open and run it in Xcode

You need **macOS 14 (Sonoma) or newer** and **Xcode 15 or newer** (free from the Mac App Store).

1. Get this folder onto your Mac:
   - **Download:** on GitHub, open the repository, switch to the branch `claude/tender-knuth-n0g40k`, click
     **Code → Download ZIP**, unzip it and open the `ClockOut` folder inside.
   - **Or with git** (Terminal):
     ```bash
     git clone -b claude/tender-knuth-n0g40k https://github.com/neonframesedits-jpg/Joycek-fashion.git
     ```
     ```bash
     open Joycek-fashion/ClockOut/ClockOut.xcodeproj
     ```
2. Double-click **`ClockOut.xcodeproj`**. Xcode opens the project.
3. **Signing (recommended):** in the left sidebar click the blue **ClockOut** project icon → target **ClockOut** →
   **Signing & Capabilities** → **Team** → choose your Apple ID ("Personal Team"). Add your Apple ID under
   *Xcode → Settings → Accounts* if it isn't listed. A free Apple ID is enough.
   *Why:* macOS ties the Accessibility permission to the app's signature. With a Personal Team it survives rebuilds.
   If you leave it on "Sign to Run Locally" it still works, but you may need to re-tick Accessibility after each rebuild.
4. At the top of the window make sure the scheme is **ClockOut** and the destination is **My Mac**.
5. Press **⌘R** (Product → Run). Nothing appears in the Dock. Look for the **clock icon in the menu bar** at the top
   right of the screen and click it.

### Keep it running without Xcode

Product → **Archive** → **Distribute App** → **Copy App** saves `Clock Out.app`. Or, after ⌘R, right-click
`Clock Out.app` under *Products* in the sidebar → **Show in Finder**. Drag the app into **/Applications** and open
it from there. Then turn on **Launch at login** in Settings (gear icon in the panel).

---

## 2. Grant permissions

**Notifications:** on first launch macOS asks to allow notifications. Click **Allow**. These are the gentle
block-start reminders and the 16:50 warning. If you missed the prompt: System Settings → Notifications → Clock Out.
Settings has a **Send a test notification** button.

**Accessibility (optional, for window titles):** Clock Out reads the *title* of the window in front, so a browser
tab on Fiverr counts as productive and YouTube as distracting. It never takes screenshots or records the screen.

1. Click the menu bar icon. The **Optional: window titles** card explains this. Click **Grant access…**.
2. macOS opens *System Settings → Privacy & Security → Accessibility*. Turn on **Clock Out** (unlock with your password
   if asked).
3. The card disappears within a few seconds once access is detected.

If the toggle is on but Clock Out still says "not granted" (common after a rebuild), select Clock Out in that list,
click **−** to remove it, then click **Grant access…** again.

Without Accessibility, Clock Out still records app names (DaVinci Resolve, Finder…), just not window titles.

---

## 3. Test the 17:00 overlay right now

Click the menu bar icon → **Simulate clock-out** (bottom left), or Settings → *Testing*.

- The full-screen "Time to clock out." screen covers every display. Tick tasks, answer the questions, enter ₦ amounts.
- **Emergency — I need more time:** type a reason (10+ characters), pick 30 or 60 minutes, and the overlay closes.
  In simulation these are logged as *simulated* and **don't use up** your 2 real extensions.
- **Cmd+Shift+Option+Q** closes the overlay for real emergencies. This is also logged.
- **Clock out** really clocks you out and saves the day, so you can check the Week tab. Click **Clock in** again to
  carry on.

---

## 4. How it works day to day

| When | What happens |
|---|---|
| Any block's start time | Gentle notification ("Deep Work 1: editing in DaVinci Resolve. Until 12:00."). |
| You click **Clock in** | Start time is recorded. App tracking starts (every 5 s). |
| 16:50 | "10 minutes to clock out" notification. |
| 17:00 | Full-screen overlay on every display: tick tasks, *What did you get done?*, *First task tomorrow?*, *Money spent (₦)*, *Given to family (₦)*, then **Clock out**. |
| Extension ends | The overlay comes back. After 2 extensions only **Clock out** is offered. |

The overlay appears on days whose plan has a `clockOut` time (Mon–Fri by default), whether or not you clocked in.
It stops once you clock out. If you clock in again after 17:00, it comes back, so overtime needs an extension.

**App tracking**
- While clocked in, every 5 seconds: frontmost app name and (with Accessibility) window title. No screenshots.
- Idle for more than 3 minutes (no keyboard, mouse or trackpad)? That stretch is removed, including the 3 minutes
  before it was noticed. The threshold is adjustable in Settings.
- The lock screen, the screensaver and Clock Out itself are ignored.

**Categories** (Settings → App categories): rules are checked top to bottom and the first match wins. Each rule
matches if the app name contains X **and** the window title contains Y (blank = anything). The defaults put
*YouTube Studio* / *TikTok Studio* above *YouTube* / *TikTok*, so your channel work counts as productive.

**Feedback** (Today tab and overlay) is computed from your data, for example:
- "You spent 4h 12m in DaVinci Resolve — 30 min more than yesterday."
- "You finished 6 of 9 tasks. Growth block was skipped 2 days in a row."
- "Distracting apps: 48 min, mostly between 13:00 and 14:00."

**Week tab:** tasks done per day, DaVinci Resolve hours (chart), clock-out times, money spent and given to family
per day plus week totals, and every override with its reason. Use the arrows for earlier weeks and
**Export week as CSV**.

---

## 5. Editing your plan

Settings → **Edit plan.json** opens the file in TextEdit. Changes are picked up automatically within 5 seconds.

```json
{
  "days" : {
    "weekday" : {
      "clockOut" : "17:00",
      "blocks" : [
        { "start" : "07:00", "title" : "Prayer & daily text" },
        { "start" : "09:00", "end" : "12:00", "title" : "Deep Work 1: editing in DaVinci Resolve" },
        { "start" : "17:00", "title" : "Clock out", "isTask" : false, "notify" : false }
      ]
    },
    "saturday" : { "blocks" : [ ... ] },
    "sunday"   : { "blocks" : [ ... ] }
  }
}
```

- `weekday` covers Monday–Friday. Add `"friday": { ... }` (or any day name) to override one day.
- Remove `clockOut` from a day for no overlay that day.
- `isTask: false` = shown in the plan but not a checkbox. `notify: false` = no notification.
- The Saturday/Sunday times are placeholders. Adjust them to your real field service and meeting times.
- If the file has a typo, a red message appears in the panel and the built-in template is used until it's fixed.

**One-off tasks:** Today tab → **Add one-off task**. Pick any date. Each task can be marked done, skipped or not
started from its **…** menu.

---

## 6. Optional: Claude coaching note

Settings → *Optional: Claude coaching note* → paste an Anthropic API key (from console.anthropic.com) →
**Save to Keychain**. The key is stored in the macOS Keychain, not in a file.

At clock-out, Clock Out sends **only**: task counts, minutes per category, DaVinci Resolve minutes (today and the
previous day), clock-in/out times, number of extensions, money spent and given, and your two typed answers.
**Window titles, app names, task names and override reasons are never sent.** Claude replies with a 3-sentence
coaching note, shown in the Today tab. Without a key, only the built-in feedback is used. API usage is billed to
your Anthropic account.

---

## 7. Your data

```
~/Library/Application Support/ClockOut/
├── plan.json            your template
├── settings.json        categories and preferences
└── days/2026-12-01.json one file per day: tasks, clock in/out, answers, overrides, app segments
```

Back it up by copying that folder. Settings → **Show data folder** opens it in Finder.

---

## Honest limits

- The overlay sits above all windows, the Dock and the menu bar, and blocks ⌘-Tab. macOS still lets you
  **Force Quit** (⌥⌘Esc) any app, including Clock Out. If you do, the overlay comes back the next time Clock Out is
  open after 17:00.
- The app isn't sandboxed. Accessibility (window titles) only works for non-sandboxed apps, and it keeps data at the
  exact path above. This is why it can't go on the Mac App Store as-is, which is fine for personal use.
- Window titles depend on the app. Most browsers show the page title. Some apps return none.

## Project layout

```
ClockOut/
├── ClockOut.xcodeproj
└── ClockOut/
    ├── ClockOutApp.swift      app entry, menu bar item
    ├── AppState.swift         clock in/out, 5-second tick, schedule, overrides, persistence
    ├── ActivityTracker.swift  frontmost app + window title sampling, idle handling
    ├── Models.swift           plan, day record, settings, category rules
    ├── DefaultPlan.swift      seed plan.json
    ├── Store.swift            JSON files in Application Support
    ├── Feedback.swift         stats and rule-based feedback
    ├── Services.swift         notifications, Keychain, launch at login, Claude API, CSV
    ├── Overlay.swift          full-screen clock-out overlay
    ├── MenuPanel.swift        menu bar panel + Today tab
    ├── StatsViews.swift       Apps tab and Week tab
    ├── SettingsView.swift     settings window
    └── Components.swift       theme and shared views
```
