<p align="center"><img src="docs/icon-1024.png" width="128" alt="PRTray icon"></p>

# PRTray

Graphite-style GitHub PR tray for your Mac menu bar, free and open source.

![PRTray](docs/screenshot.png)

## Features

- One native menu, one line per PR (repo, number, title, failing CI, conflicts, author, age), grouped like a review inbox: needs your review, returned to you, approved, waiting for reviewers, drafts, merging and recently merged, waiting for author.
- Inbox: your GitHub notifications from the last 7 days, grouped Today, Yesterday, then by day, newest first. Mentions and review requests always show; other threads show only when a person (not a bot, CI or you) commented, and every row names who. Click to open and mark read. "Mark these as read" marks only the threads PRTray lists, never the rest of your GitHub notifications.
- Menu bar badge with the number of PRs that need your attention, and a "!" when GitHub cannot be reached so a broken connection never looks like an empty inbox.
- Notifications when a review is requested, changes are requested, a PR is approved, CI fails, or a PR is merged or closed, and when someone @mentions you or your team.
- Pinned repos: list the repos you care about and they sort first in every section. An optional owner filter limits the tray to specific users or organizations.
- Global shortcut (Option-Command-G) to open the tray, launch at login and a configurable refresh interval, all under **Preferences** in the tray.
- Sign in with GitHub in a few clicks. No `gh` required.
- Native SwiftUI, no Dock icon, macOS 14 or later.

## Install

Download the latest `PRTray.dmg` from [Releases](https://github.com/Akkikens/prtray/releases), open it, and drag PRTray to Applications.

Or with Homebrew (to be published):

    brew install --cask akkikens/tap/prtray

## Sign in

Choose **Sign in with GitHub...** from the tray. PRTray shows a one-time code; click **Copy code & open github.com/login/device**, paste the code, and approve. PRTray requests the `repo` and `read:org` scopes. GitHub has no narrower scope that covers pull requests and notifications in private repos, so `repo` is broad: it technically allows writing. PRTray only reads pull requests and notifications, and its single write is marking a notification thread as read when you open it or choose to mark the listed ones.

If an organization restricts OAuth app access, an owner has to approve PRTray before its private PRs show up. You can request approval from [github.com/settings/applications](https://github.com/settings/applications), or ask an org owner to allow it under the organization's third-party access settings.

Developers who already use the GitHub CLI do not need to sign in: when there is no PRTray token in the Keychain, PRTray uses `gh auth token` automatically.

## Settings

Open **Settings...** in the tray to set pinned repos (a comma-separated list such as `acme/web, acme/api`) and an optional owner filter (such as `acme`). You can paste `@names` and github.com URLs; the window shows what will be saved and anything it has to skip.

Notifications, launch at login, the global shortcut and the refresh interval are under **Preferences** in the tray.

## Build from source

Requires Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

    xcodegen generate
    xcodebuild -project PRTray.xcodeproj -scheme PRTray -configuration Release \
      -derivedDataPath build CODE_SIGN_IDENTITY=- build
    open build/Build/Products/Release/PRTray.app

To use your own GitHub OAuth App for sign-in, create one at github.com/settings/developers, enable **Device Flow**, and put its client ID in `project.yml` as `GitHubClientID`. The client ID is public by design; there is no client secret.

Run with `-demo` to see sample data (used for the screenshot):

    open build/Build/Products/Release/PRTray.app --args -demo

Run the tests (logic only, no app launch, no network):

    xcodebuild test -project PRTray.xcodeproj -scheme PRTray -destination platform=macOS

The `MAS` configuration is a sandboxed variant for a possible Mac App Store build, without the `gh` fallback and the update check: add `-configuration MAS`.

## Privacy

Your GitHub token stays in the macOS Keychain on your Mac. PRTray connects to:

- `api.github.com` for pull requests, notifications and the update check,
- `avatars.githubusercontent.com` for author avatars,
- `github.com` for sign-in.

The only thing PRTray changes on your account is marking notification threads as read. If you are not signed in and the GitHub CLI is installed, PRTray runs `gh auth token` locally to borrow its token. There is no analytics and no server of ours in between. See [docs/appstore/privacy-policy.md](docs/appstore/privacy-policy.md).

PRTray is an independent project and is not affiliated with GitHub or Graphite.

## License

MIT. See [LICENSE](LICENSE).
