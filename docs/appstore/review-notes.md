# App Review notes (draft)

Text for the "Notes" field of a Mac App Store submission. Not submitted.

PRTray is a menu bar app. It has no Dock icon and no main window: after launch, look for the pull request icon on the right side of the menu bar and click it.

**Trying it without a GitHub account.** Click the icon and choose "Try it with sample data". The tray fills with sample pull requests and notifications and makes no GitHub requests for them. A banner at the top of the menu says sample data is showing and turns it off. The same mode is under Preferences > Demo mode (sample data), and can be started with the `-demo` launch argument.

**Signing in.** Choose "Sign in with GitHub…". PRTray uses GitHub's OAuth device flow: it shows a one-time code, opens github.com/login/device in the browser, and waits for approval there. PRTray never sees the password. The token is stored in the macOS Keychain.

**Why the `repo` scope.** GitHub has no narrower OAuth scope that lists pull requests and notifications in private repositories. PRTray only reads them. Its single write is marking a notification thread as read.

**Network.** The app connects to api.github.com, avatars.githubusercontent.com and github.com only.

**Global shortcut.** Option-Command-G opens the tray. It can be turned off under Preferences.

**Launch at login.** Off by default, opt in under Preferences (SMAppService).
