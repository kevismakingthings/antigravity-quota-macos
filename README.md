# Antigravity Quota for macOS

Menu bar app and desktop widget showing your remaining Antigravity quota, reset times and running jobs.
macOS port of [antigravity-quota-gnome](https://github.com/kevismakingthings/antigravity-quota-gnome).

![Cards for each plan](docs/cards.png)

- 5-hour and weekly limits for every model group, with live countdowns
- Running jobs from the Antigravity app, CLI, IDE and remote CLI sessions, with step progress
- Alerts for low quota, resets, finished jobs and jobs waiting on you
- Optional floating pill, medium and large desktop widgets, and a demo mode

It only runs local `agy` commands (`usage`, `/credits`, `conversations list`), which use no model quota.

## Build

**Menu bar app only**: needs just the Command Line Tools:

```bash
Scripts/build-app.sh
```

**With the desktop widget**: needs Xcode 16+ and XcodeGen (`brew install xcodegen`):

```bash
xcodegen generate && open AntigravityQuota.xcodeproj
```

Choose your team under Signing & Capabilities for the app and widget targets, then Run. If your team can't use the
App Group ID, change it in both `.entitlements` files and in `WidgetShare.swift`.

**DMG**: `Scripts/build-dmg.sh`. Set `TEAM_ID` to sign with a Developer ID, and `NOTARY_PROFILE` to notarize.

Tests: `swift test`

## Live updates

Quota refreshes every 5 minutes and on wake; jobs are read from Antigravity's local transcripts every 10 seconds.
For instant updates, turn on either option in **Settings → Setup**:

- **Hooks** adds one entry to `~/.gemini/config/hooks.json`.
- **Status line** sets `statusLine` in `~/.gemini/antigravity-cli/settings.json`, unless you already use one.

Both keep your other settings, save a backup, and run `~/.local/bin/antigravity-quota-helper`.

## Limits

- Widgets need a signed build. The ad-hoc DMG from CI runs the menu bar app, but its widget can't receive data.
- Unsigned downloads are blocked by Gatekeeper until allowed in System Settings → Privacy & Security.
- Cloud sessions at antigravity.google.com have no local record, so they don't appear.

Data is stored in `~/Library/Application Support/AntigravityQuota`.
