import Foundation
import Observation
import ServiceManagement
import UserNotifications
import AppKit

@Observable
@MainActor
final class Store: NSObject, UNUserNotificationCenterDelegate {
    var snapshot = Snapshot()
    var inbox: [InboxItem] = []
    var inboxError: LoadError?
    var inboxUnread: Int { inbox.filter(\.unread).count }
    var inboxUnreadMentions: Int { inbox.filter { $0.unread && $0.isMention }.count }
    var inboxDays: [InboxDay] { InboxDay.group(shownInbox) }
    /// What the Inbox menu lists right now. "Mark as read" acts on exactly this.
    var shownInbox: [InboxItem] { mentionsOnly ? inbox.filter(\.isMention) : inbox }
    var shownUnread: Int { shownInbox.filter(\.unread).count }
    var mentionsOnly: Bool { didSet { UserDefaults.standard.set(mentionsOnly, forKey: "inboxMentionsOnly") } }
    var peopleOnly: Bool { didSet { UserDefaults.standard.set(peopleOnly, forKey: "inboxPeopleOnly") } }
    var showInbox: Bool { didSet { UserDefaults.standard.set(showInbox, forKey: "showInbox") } }
    var error: LoadError?
    var lastRefreshed: Date?
    var isLoading = false
    /// One short line at the top of the menu for things that failed quietly before
    /// (launch at login, marking read). Cleared by the next refresh.
    var notice: String?
    var avatars: [URL: NSImage] = [:]
    var visible: Set<String> {
        didSet { UserDefaults.standard.set(Array(visible), forKey: "visibleSections") }
    }
    private var avatarsRequested: Set<URL> = []

    var demo = Demo.launchFlag
    var signedInLogin: String? = UserDefaults.standard.string(forKey: "githubLogin")
    var hasKeychainToken = Keychain.read() != nil
    var updateTag: String?
    var updateURL: URL?
    /// Saved through `saveFilters`, which refreshes once for both fields.
    private(set) var pinnedRepos: String
    var ghLogin: String?
    private(set) var ownersFilter: String
    var parsedOwners: [String] { Filters.owners(ownersFilter).kept }
    var usingGH: Bool { client.usingGH && !hasKeychainToken }

    /// No token at all (and not showing sample data): the menu shrinks to a sign-in prompt.
    var isSignedOut: Bool {
        if demo { return false }
        if case .noToken = error { return true }
        return false
    }
    var hasLoaded: Bool { lastRefreshed != nil || error != nil }
    var menuBarBadge: String? {
        RowText.badge(count: snapshot.attentionCount, hasError: error != nil && !demo, signedOut: isSignedOut)
    }
    var menuBarAccessibility: String {
        RowText.accessibility(count: snapshot.attentionCount, hasError: error != nil && !demo, signedOut: isSignedOut)
    }

    /// Signed in with PRTray's own token, loaded fine, and nothing anywhere: the usual cause is an
    /// organization that has not approved the OAuth app yet.
    var looksEmptyForOrg: Bool {
        hasKeychainToken && !demo && error == nil && lastRefreshed != nil
            && SectionID.allCases.allSatisfy { snapshot.data($0).count == 0 }
    }

    /// The usual choices, plus whatever is saved, so the picker always has a selected row.
    static func pollChoices(including current: Int) -> [Int] {
        Array(Set([1, 3, 5, 10, 15, max(1, current)])).sorted()
    }

    static func parsePinned(_ s: String) -> Set<String> { Set(Filters.pinned(s).kept) }

    var pollMinutes: Int { didSet { UserDefaults.standard.set(pollMinutes, forKey: "pollMinutes"); schedule() } }
    var notificationsOn: Bool {
        didSet { UserDefaults.standard.set(notificationsOn, forKey: "notificationsOn"); if notificationsOn { requestAuth() } }
    }
    /// The user turned notifications off for PRTray in System Settings (or denied the prompt).
    var notificationsDenied = false
    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                notice = "Couldn't change Launch at login: \(error.localizedDescription)"
            }
        }
    }
    var hotKeyOn: Bool {
        didSet {
            UserDefaults.standard.set(hotKeyOn, forKey: "hotKeyOn")
            if hotKeyOn { HotKey.register() } else { HotKey.unregister() }
            hotKeyActive = HotKey.isActive
        }
    }
    /// False when the shortcut is on but another app owns ⌥⌘G.
    var hotKeyActive = false

    private let client = GitHubClient()
    private var previous: Snapshot?
    private var timer: Timer?

    override init() {
        let d = UserDefaults.standard
        pollMinutes = d.object(forKey: "pollMinutes") as? Int ?? 3
        notificationsOn = d.object(forKey: "notificationsOn") as? Bool ?? true
        let saved = d.stringArray(forKey: "visibleSections")
        visible = Set(saved ?? SectionID.allCases.map(\.rawValue))
        pinnedRepos = d.string(forKey: "pinnedRepos") ?? ""
        ownersFilter = d.string(forKey: "ownersFilter") ?? ""
        mentionsOnly = d.object(forKey: "inboxMentionsOnly") as? Bool ?? false
        showInbox = d.object(forKey: "showInbox") as? Bool ?? true
        peopleOnly = d.object(forKey: "inboxPeopleOnly") as? Bool ?? true
        hotKeyOn = d.object(forKey: "hotKeyOn") as? Bool ?? true
        super.init()
        UNUserNotificationCenter.current().delegate = self
        if notificationsOn { requestAuth() }
        checkNotificationStatus()
        if hotKeyOn { HotKey.register() }
        hotKeyActive = HotKey.isActive
        schedule()
        Task { await refresh() }
        #if !MAS
        Task { await checkForUpdate() }
        let daily = Timer(timeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkForUpdate() }
        }
        RunLoop.main.add(daily, forMode: .common)
        #endif
        if CommandLine.arguments.contains("-testNotification") { Task { try? await Task.sleep(for: .seconds(2)); sendTestNotification() } }
    }

    /// Posts a sample notification, or opens System Settings when notifications are blocked,
    /// so the button always does something visible.
    func sendTestNotification() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let denied = s.authorizationStatus == .denied
            Task { @MainActor in
                self.notificationsDenied = denied
                if denied { self.openNotificationSettings(); return }
                let c = UNMutableNotificationContent()
                c.title = "PRTray test notification"
                c.body = "Notifications are working."
                c.sound = .default
                c.userInfo = ["url": "https://github.com/pulls"]
                do {
                    try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
                } catch {
                    self.notice = "Couldn't send a notification: \(error.localizedDescription)"
                }
            }
        }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func isVisible(_ id: SectionID) -> Bool { visible.contains(id.rawValue) }
    func toggle(_ id: SectionID) {
        if visible.contains(id.rawValue) { visible.remove(id.rawValue) } else { visible.insert(id.rawValue) }
    }

    /// Fetches avatars once and caches them as 16pt circles.
    private func loadAvatars(_ snap: Snapshot) {
        let urls = Set(snap.sections.values.flatMap { $0.prs.prefix(5) }.compactMap(\.avatarURL))
        for url in urls where !avatarsRequested.contains(url) {
            avatarsRequested.insert(url)
            Task {
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      let img = NSImage(data: data) else { avatarsRequested.remove(url); return }
                avatars[url] = Self.circle(img, size: 16)
            }
        }
    }

    private static func circle(_ img: NSImage, size: CGFloat) -> NSImage {
        let out = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            NSBezierPath(ovalIn: r).addClip()
            img.draw(in: r)
            return true
        }
        return out
    }

    private func schedule() {
        timer?.invalidate()
        let t = Timer(timeInterval: Double(max(1, pollMinutes)) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: - Refresh

    /// Bumped whenever a new refresh starts or the account, filter or mode changes. A refresh
    /// applies its results only while its generation is still current, so a slow request can
    /// never repaint the tray with data from a signed-out account or an old filter.
    private var generation = 0
    private var refreshTask: Task<Void, Never>?

    /// Only one refresh runs at a time. A plain refresh does nothing while one is in flight;
    /// a forced one cancels it and starts over with the current settings.
    func refresh(force: Bool = false) async {
        if demo {
            invalidate()
            snapshot = Demo.snapshot()
            inbox = Demo.inbox()
            inboxError = nil
            // Merge, never replace: real avatars stay cached for when demo mode is turned off.
            avatars.merge(Demo.avatars()) { _, new in new }
            error = nil
            lastRefreshed = Date()
            return
        }
        if let running = refreshTask {
            guard force else { return }
            running.cancel()
        }
        generation += 1
        let gen = generation
        isLoading = true
        notice = nil
        let task = Task { await self.load(gen) }
        refreshTask = task
        await task.value
        if gen == generation {
            refreshTask = nil
            isLoading = false
        }
    }

    /// Drops any refresh in flight; its results will be ignored.
    private func invalidate() {
        generation += 1
        refreshTask?.cancel()
        refreshTask = nil
        isLoading = false
    }

    /// Forget the last poll, so the next one is a baseline and not a diff. Needed whenever the
    /// account or the owner filter changes: PRs that merely came into view are not news.
    private func resetDiffBaseline() {
        previous = nil
        previousInbox = nil
    }

    private func load(_ gen: Int) async {
        let owners = parsedOwners
        let pinned = Self.parsePinned(pinnedRepos)
        checkNotificationStatus()
        do {
            let snap = try await client.fetchSnapshot(owners: owners, pinned: pinned)
            guard gen == generation else { return }
            let prev = previous
            previous = snap
            snapshot = snap
            loadAvatars(snap)
            error = nil
            lastRefreshed = Date()
            if let prev, notificationsOn {
                for e in Diff.events(old: prev, new: snap) { notify(e.title, e.pr) }
                let gone = Diff.gone(old: prev, new: snap)
                if !gone.isEmpty {
                    let states = await client.states(of: gone.map(\.id))
                    guard gen == generation else { return }
                    for e in Diff.closed(gone, states: states) { notify(e.title, e.pr) }
                }
            }
            if usingGH, ghLogin == nil, let t = client.currentTokenForLogin, let l = await client.fetchLogin(token: t) {
                guard gen == generation else { return }
                ghLogin = l
            }
        } catch {
            guard gen == generation else { return }
            let e = (error as? LoadError) ?? .api(error.localizedDescription)
            self.error = e
            if e.needsSignIn {
                // The token is gone: a count from the last good poll must not stay in the menu bar.
                syncAuthState()
                snapshot = Snapshot()
                inbox = []
                resetDiffBaseline()
            }
        }
        guard gen == generation else { return }
        if showInbox { await loadInbox(gen, owners: owners) }
    }

    /// Re-reads what the Keychain actually holds, after anything that may have removed the token.
    private func syncAuthState() {
        hasKeychainToken = Keychain.read() != nil
        if !hasKeychainToken {
            signedInLogin = nil
            UserDefaults.standard.removeObject(forKey: "githubLogin")
        }
    }

    // MARK: - Inbox

    private var previousInbox: [InboxItem]?

    /// Fails on its own: a notifications error shows in the Inbox menu and leaves the PR sections alone.
    private func loadInbox(_ gen: Int, owners: [String]) async {
        do {
            let items = try await client.fetchInbox(peopleOnly: peopleOnly, owners: owners)
            guard gen == generation else { return }
            if let prev = previousInbox, notificationsOn {
                for m in Diff.mentions(old: prev, new: items) { notify(m) }
            }
            previousInbox = items
            inbox = items
            inboxError = nil
        } catch {
            guard gen == generation else { return }
            let e = (error as? LoadError) ?? .api(error.localizedDescription)
            inboxError = e
            if e.needsSignIn { syncAuthState() }
        }
    }

    func setPeopleOnly(_ on: Bool) {
        peopleOnly = on
        guard !demo else { return }
        Task { await refresh(force: true) }
    }

    func setShowInbox(_ on: Bool) {
        showInbox = on
        Task { await refresh(force: true) }
    }

    func setDemo(_ on: Bool) {
        guard demo != on else { return }
        demo = on
        invalidate()
        resetDiffBaseline()
        if !on {
            snapshot = Snapshot()
            inbox = []
            lastRefreshed = nil
        }
        Task { await refresh(force: true) }
    }

    private func setUnread(_ ids: Set<String>, _ unread: Bool) {
        for i in inbox.indices where ids.contains(inbox[i].id) { inbox[i].unread = unread }
    }

    func open(_ item: InboxItem) {
        NSWorkspace.shared.open(item.url)
        guard item.unread, !demo else { return }
        setUnread([item.id], false)
        Task {
            if await !client.markRead(item.id) { setUnread([item.id], true) }
        }
    }

    /// Marks read only the unread threads the Inbox menu is showing. Threads PRTray hides
    /// (watching, CI, bots, other owners, older than a week) keep their state on GitHub.
    func markShownRead() {
        let ids = shownInbox.filter(\.unread).map(\.id)
        guard !ids.isEmpty else { return }
        setUnread(Set(ids), false)
        guard !demo else { return }
        Task {
            let failed = await client.markRead(ids)
            guard !failed.isEmpty else { return }
            setUnread(failed, true)
            notice = failed.count == 1 ? "Couldn't mark 1 notification as read." : "Couldn't mark \(failed.count) notifications as read."
        }
    }

    private func notify(_ m: Diff.Mention) {
        let c = UNMutableNotificationContent()
        c.title = m.title
        c.body = "\(m.item.shortRepo)" + (m.item.number.map { " #\($0)" } ?? "") + ": \(m.item.title)"
        c.sound = .default
        c.userInfo = ["url": m.item.url.absoluteString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    // MARK: - Auth

    private var flow: DeviceFlow?

    func signIn() {
        // A second click while the window is open must not start a second device flow.
        if flow != nil, Windows.isOpen("signin") {
            Windows.focus("signin")
            return
        }
        flow?.cancel()
        let f = DeviceFlow()
        flow = f
        f.onToken = { [weak self] token in
            guard let self else { return }
            Task { @MainActor in await self.finishSignIn(token) }
        }
        Windows.show("signin", title: "Sign in to GitHub", onClose: { [weak self] in self?.flow?.cancel(); self?.flow = nil }) { SignInView(flow: f) }
        f.start()
    }

    private func finishSignIn(_ token: String) async {
        guard Keychain.save(token) else {
            flow?.fail("PRTray couldn't save the token to your Keychain. Unlock the Keychain and try again.")
            syncAuthState()
            return
        }
        hasKeychainToken = true
        demo = false
        // A different account may have been showing (the gh fallback): start clean.
        invalidate()
        resetDiffBaseline()
        snapshot = Snapshot()
        inbox = []
        ghLogin = nil
        client.resetToken()
        if let login = await client.fetchLogin(token: token) {
            signedInLogin = login
            UserDefaults.standard.set(login, forKey: "githubLogin")
        }
        Windows.close("signin")
        await refresh(force: true)
    }

    func signOut() {
        Keychain.delete()
        hasKeychainToken = false
        signedInLogin = nil
        UserDefaults.standard.removeObject(forKey: "githubLogin")
        client.resetToken()
        invalidate()
        resetDiffBaseline()
        snapshot = Snapshot()
        inbox = []
        ghLogin = nil
        lastRefreshed = nil
        Task { await refresh(force: true) }
    }

    func showSettings() { Windows.show("settings", title: "PRTray Settings") { SettingsView(store: self) } }

    /// Saves both Settings fields and refreshes once.
    func saveFilters(pinned: String, owners: String) {
        let ownersChanged = Filters.owners(owners).kept != parsedOwners
        pinnedRepos = pinned
        ownersFilter = owners
        UserDefaults.standard.set(pinned, forKey: "pinnedRepos")
        UserDefaults.standard.set(owners, forKey: "ownersFilter")
        if ownersChanged { resetDiffBaseline() }
        Task { await refresh(force: true) }
    }

    // MARK: - Updates

    #if !MAS
    /// Not compiled into a Mac App Store build, which may only update through the Store.
    func checkForUpdate() async {
        guard let url = URL(string: "https://api.github.com/repos/Akkikens/prtray/releases/latest") else { return }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("PRTray", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else { return }
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        if Version.isNewer(tag, than: current) {
            updateTag = tag
            updateURL = (json["html_url"] as? String).flatMap { URL(string: $0) } ?? URL(string: "https://github.com/Akkikens/prtray/releases/latest")
        } else {
            updateTag = nil
        }
    }
    #endif

    // MARK: - Notifications

    private func requestAuth() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
            Task { @MainActor in self?.checkNotificationStatus() }
        }
    }

    private func checkNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] s in
            let denied = s.authorizationStatus == .denied
            Task { @MainActor in self?.notificationsDenied = denied }
        }
    }

    private func notify(_ title: String, _ pr: PR) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = "\(pr.shortRepo) #\(pr.number): \(pr.title)"
        c.sound = .default
        c.userInfo = ["url": pr.url.absoluteString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) {
            await MainActor.run { _ = NSWorkspace.shared.open(url) }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
