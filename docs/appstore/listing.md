# Mac App Store listing (draft)

Draft copy for a possible Mac App Store submission. Nothing here has been submitted. PRTray currently ships as a notarized DMG and a Homebrew cask.

- **Name:** PRTray
- **Subtitle:** Pull requests in your menu bar
- **Category:** Developer Tools
- **Price:** Free
- **Support URL:** https://github.com/Akkikens/prtray/issues
- **Marketing URL:** https://github.com/Akkikens/prtray
- **Privacy policy URL:** https://github.com/Akkikens/prtray/blob/main/docs/appstore/privacy-policy.md
- **Copyright:** Copyright © 2026 Akshay Kalapgar

## Promotional text

See which pull requests need you without opening a browser tab.

## Description

PRTray puts your GitHub pull requests in the Mac menu bar. One click shows what needs your review, what came back to you with changes requested, what is approved and ready, and what is still waiting on someone else.

- One native menu, one line per pull request, grouped like a review inbox.
- Each row shows the repo, number, title, failing CI, merge conflicts and age.
- Inbox: your GitHub notifications from the last 7 days, grouped by day. Mentions and review requests always show. Bot and CI noise is hidden.
- A badge in the menu bar counts the pull requests that need your attention.
- Notifications when a review is requested, changes are requested, a pull request is approved, CI fails, a pull request is merged or closed, or someone mentions you.
- Pin the repos you care about so they sort first. Limit the tray to specific users or organizations.
- Global shortcut to open the tray, launch at login, and a refresh interval you choose.
- Sign in with GitHub in a few clicks. Your token stays in the macOS Keychain.

No account with us, no analytics, no server in between. PRTray talks directly to GitHub.

PRTray is free and open source. It is an independent project and is not affiliated with GitHub.

## Keywords

pull request, code review, menu bar, PR, review, developer, notifications, inbox, merge, CI

## App Privacy answers

- Data collected by the developer: none.
- Tracking: none.

## Screenshots

Mac App Store screenshots must be 16:10 at 1280x800, 1440x900, 2560x1600 or 2880x1800. `docs/screenshot.png` is 802x1444 and predates the Inbox, so it cannot be used. Capture new ones from a build launched with `-demo -openTray` and save them under `docs/appstore/screenshots/`.

## Before submitting

- Build with `-configuration MAS` (sandboxed, no `gh` fallback, no update check) and test sign-in, the Keychain, launch at login and the global shortcut under the sandbox. This has not been done yet.
- Add an export options plist with method `app-store-connect`.
