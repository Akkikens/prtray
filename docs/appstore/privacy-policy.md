# PRTray privacy policy

Last updated: 1 December 2026

PRTray is a menu bar app that shows your GitHub pull requests and notifications. It is made by Akshay Kalapgar and is open source: https://github.com/Akkikens/prtray

## What we collect

Nothing. PRTray has no server, no account system, no analytics and no crash reporting. The developer receives no data from the app.

## What stays on your Mac

- Your GitHub access token, in the macOS Keychain.
- Your settings (pinned repos, owner filter, visible sections, refresh interval), in the app's preferences.
- Your GitHub login name, to show which account is signed in.

Signing out deletes the token from the Keychain.

## What PRTray sends, and to whom

PRTray talks directly to GitHub and to no one else:

- `api.github.com`: lists your pull requests and notifications using your token, and checks for a new PRTray release (without your token).
- `avatars.githubusercontent.com`: downloads the avatars of pull request authors.
- `github.com`: the sign-in page where you approve PRTray.

GitHub handles these requests under its own privacy statement: https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement

## What PRTray changes on your GitHub account

Only one thing: it marks a notification thread as read when you open it from PRTray, or when you choose to mark the listed threads as read. It does not write to repositories, pull requests or issues, although the `repo` permission GitHub grants would technically allow it.

## The GitHub CLI

If you are not signed in to PRTray and the GitHub CLI (`gh`) is installed, the direct download build runs `gh auth token` on your Mac and uses that token the same way. The token is held in memory only. A Mac App Store build does not do this.

## Contact

Open an issue at https://github.com/Akkikens/prtray/issues
