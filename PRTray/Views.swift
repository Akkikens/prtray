import SwiftUI

/// The tray: a plain native menu, one line per PR.
struct TrayMenu: View {
    let store: Store
    private let maxRows = 5

    var body: some View {
        #if !MAS
        if let tag = store.updateTag, let url = store.updateURL {
            Button("Update available: \(tag)") { NSWorkspace.shared.open(url) }
            Divider()
        }
        #endif
        if store.demo {
            Button("Demo mode: showing sample data. Turn off") { store.setDemo(false) }
            Divider()
        }
        if let notice = store.notice {
            Label(notice, systemImage: "exclamationmark.triangle")
            Divider()
        }
        if store.isSignedOut {
            // First run: the one thing to do comes first, not under seven empty sections.
            Button("Sign in with GitHub…") { store.signIn() }
            Text("See your pull requests and review requests here.")
            Button("Try it with sample data") { store.setDemo(true) }
            Divider()
        } else {
            if let err = store.error {
                Label(err.userMessage, systemImage: "exclamationmark.triangle")
                if err.needsSignIn { Button("Sign in again…") { store.signIn() } }
                Divider()
            }
            if !store.hasLoaded {
                Text("Loading pull requests…")
                Divider()
            } else {
                if store.showInbox {
                    InboxMenu(store: store)
                    Divider()
                }
                ForEach(SectionID.allCases.filter(store.isVisible)) { id in
                    let data = store.snapshot.data(id)
                    Section("\(id.title) (\(data.count))") {
                        ForEach(data.prs.prefix(maxRows)) { pr in
                            Button { NSWorkspace.shared.open(pr.url) } label: {
                                PRLabel(pr: pr, showAuthor: id.showsAuthor, avatar: pr.avatarURL.flatMap { store.avatars[$0] })
                            }
                        }
                        if data.count > maxRows, let url = id.seeAllURL(owners: store.parsedOwners) {
                            Button("See all on GitHub") { NSWorkspace.shared.open(url) }
                        }
                    }
                    Divider()
                }
                if store.looksEmptyForOrg, let url = URL(string: "https://github.com/settings/applications") {
                    Button("Missing organization PRs? Approve PRTray on GitHub") { NSWorkspace.shared.open(url) }
                    Divider()
                }
            }
            Button(store.isLoading ? "Refreshing…" : "Refresh") { Task { await store.refresh() } }.disabled(store.isLoading)
            if !store.demo, let updated = RowText.updated(store.lastRefreshed) { Text(updated) }
            Menu("Sections to display") {
                ForEach(SectionID.allCases) { id in
                    Toggle(id.title, isOn: Binding(get: { store.isVisible(id) }, set: { _ in store.toggle(id) }))
                }
                Divider()
                Toggle("Inbox (GitHub notifications)", isOn: Binding(get: { store.showInbox }, set: { store.setShowInbox($0) }))
            }
        }
        PreferencesMenu(store: store)
        Button("Settings…") { store.showSettings() }
        Button("Open GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/pulls")!) }
        Divider()
        if store.hasKeychainToken {
            Button("Sign out" + (store.signedInLogin.map { " (@\($0))" } ?? "")) { store.signOut() }
        } else if !store.isSignedOut {
            if store.usingGH { Text("Signed in via gh" + (store.ghLogin.map { " (@\($0))" } ?? "")) }
            Button("Sign in with GitHub…") { store.signIn() }
        }
        if store.hotKeyOn && store.hotKeyActive { Text("Shortcut to open tray  ⌥⌘G") }
        Button("Quit PRTray") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
    }
}

/// Everything that is a preference and not a section: it used to hide under "Sections to display".
struct PreferencesMenu: View {
    let store: Store

    var body: some View {
        Menu("Preferences") {
            Toggle("Notifications", isOn: Binding(get: { store.notificationsOn }, set: { store.notificationsOn = $0 }))
            if store.notificationsOn && store.notificationsDenied {
                Button("Notifications are blocked. Open System Settings…") { store.openNotificationSettings() }
            }
            Button("Send test notification") { store.sendTestNotification() }
            Divider()
            Toggle("Launch at login", isOn: Binding(get: { store.launchAtLogin }, set: { store.launchAtLogin = $0 }))
            Toggle("Global shortcut ⌥⌘G", isOn: Binding(get: { store.hotKeyOn }, set: { store.hotKeyOn = $0 }))
            if store.hotKeyOn && !store.hotKeyActive {
                Text("⌥⌘G is in use by another app")
            }
            Divider()
            Picker("Refresh every", selection: Binding(get: { store.pollMinutes }, set: { store.pollMinutes = $0 })) {
                ForEach(Store.pollChoices(including: store.pollMinutes), id: \.self) { m in
                    Text("\(m) min").tag(m)
                }
            }
            Divider()
            Toggle("Demo mode (sample data)", isOn: Binding(get: { store.demo }, set: { store.setDemo($0) }))
        }
    }
}

struct PRLabel: View {
    let pr: PR
    let showAuthor: Bool
    let avatar: NSImage?

    var body: some View {
        let text = RowText.pr(pr, showAuthor: showAuthor)
        if let avatar {
            Label { Text(verbatim: text) } icon: { Image(nsImage: avatar) }
        } else {
            Text(verbatim: text)
        }
    }
}

/// GitHub notifications that involve you, last 7 days, grouped by day, newest first.
struct InboxMenu: View {
    let store: Store
    private let maxPerDay = 15

    var body: some View {
        Menu(RowText.inboxHeading(unread: store.inboxUnread, mentions: store.inboxUnreadMentions)) {
            if let err = store.inboxError {
                Label(err.userMessage, systemImage: "exclamationmark.triangle")
                Divider()
            }
            let days = store.inboxDays
            if days.isEmpty && store.inboxError == nil {
                Text(store.mentionsOnly ? "No mentions in the last 7 days" : "Nothing in the last 7 days")
            }
            ForEach(days) { day in
                Section(day.title) {
                    ForEach(day.items.prefix(maxPerDay)) { item in
                        Button { store.open(item) } label: { Text(verbatim: RowText.inbox(item)) }
                    }
                    if day.items.count > maxPerDay {
                        Menu("\(day.items.count - maxPerDay) more") {
                            ForEach(day.items.dropFirst(maxPerDay)) { item in
                                Button { store.open(item) } label: { Text(verbatim: RowText.inbox(item)) }
                            }
                        }
                    }
                }
            }
            Divider()
            Toggle("People only (hide bots, CI and your own activity)", isOn: Binding(get: { store.peopleOnly }, set: { store.setPeopleOnly($0) }))
            Toggle("Mentions only", isOn: Binding(get: { store.mentionsOnly }, set: { store.mentionsOnly = $0 }))
            Divider()
            // Only what is listed above: threads PRTray hides keep their state on GitHub.
            Button(store.shownUnread > 0 ? "Mark these \(store.shownUnread) as read" : "Mark as read") { store.markShownRead() }
                .disabled(store.shownUnread == 0)
            Button("Open github.com/notifications") { NSWorkspace.shared.open(URL(string: "https://github.com/notifications")!) }
        }
    }
}
