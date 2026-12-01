# Changelog

## Unreleased
- "Mark all as read" is now "Mark these as read": it marks only the unread threads the Inbox lists. It used to mark every notification on your GitHub account read, including ones PRTray never showed.
- Signing out, signing in or changing the owner filter can no longer leave the previous results on screen, and no longer sets off a burst of "Review requested" alerts for PRs that only came into view.
- A new reply from a person on a mention you have not read yet is announced.
- The menu bar shows "!" when GitHub cannot be reached or the token was rejected, instead of looking like an empty inbox.
- PR rows show the repo, failing CI, conflicts, the author on other people's PRs, and age.
- Signed out, the tray starts with Sign in and an option to try sample data.
- New Preferences submenu for notifications, launch at login, the global shortcut (which can now be turned off) and the refresh interval. Blocked notifications link to System Settings.
- Settings shows what will be saved, accepts @names and github.com URLs, and has a Cancel button. Saving refreshes once.
- Sign-in window confirms the copied code, explains the requested scopes and shows when you are signed in.
- Shorter error messages, with a Sign in again button when the token was rejected.
- Fixed a possible crash when two refreshes overlapped, and avatars disappearing after Demo mode.

## 1.1.1
- Returned to you: a reviewer who asked for changes and then came back with a plain comment review (which clears your re-request) now puts the PR back in Returned, as long as you have not pushed since. Merging main into your branch no longer counts as a push.

## 1.1.0
- Inbox: "People only" (on by default) hides threads that only moved because of a bot, CI or your own activity. Mentions and review requests always show; every row names the person behind it, and non-mention rows show when they commented.
- Inbox: days with more than 15 items open the rest in a submenu instead of sending you to github.com.
- Inbox: GitHub notifications that involve you (mentions, review requests, comments, assignments, your threads) from the last 7 days, grouped by day (Today, Yesterday, then weekday), newest first. Unread rows are marked ●, mentions @. Clicking a row opens it and marks it read; "Mentions only" filter and "Mark all as read". Toggle it under Sections to display.
- Desktop notification when someone @mentions you or your team.

## 1.0.0

First public release.

- Graphite-style PR tray in the macOS menu bar: needs your review, returned to you, approved, waiting for reviewers, drafts, merging, waiting for author.
- Sign in with GitHub (OAuth device flow); token stored in the macOS Keychain. Falls back to `gh auth token` when signed out.
- Pinned repos setting: pinned repos sort first in every section.
- Notifications for review requests, changes requested, approvals, failing CI, merged and closed PRs.
- Global shortcut (Option-Command-G) to open the tray, launch at login, configurable polling.
- Update check against GitHub Releases.
- Demo mode (`-demo`) with fake data for screenshots.
