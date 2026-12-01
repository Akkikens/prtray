import Foundation

// Pure logic with no AppKit, network or Store dependency, so the logic-only test target can compile it.

/// Parses the two Settings fields. Entries that cannot be used are returned as `skipped`
/// so the Settings window can say so instead of dropping them silently.
enum Filters {
    struct Result: Equatable {
        var kept: [String] = []
        var skipped: [String] = []
    }

    private static let separators: Set<Character> = [",", ";", "\n", "\t", " "]
    /// The underscore is for Enterprise Managed Users, whose logins end in "_shortcode".
    private static let loginChars = Set("abcdefghijklmnopqrstuvwxyz0123456789-_")
    private static let repoChars = Set("abcdefghijklmnopqrstuvwxyz0123456789-_.")

    /// Lowercases and strips what people naturally paste: a leading "@", a github.com URL prefix,
    /// a trailing slash or ".git".
    static func clean(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespaces).lowercased()
        for p in ["https://github.com/", "http://github.com/", "github.com/"] where t.hasPrefix(p) {
            t.removeFirst(p.count)
        }
        while t.hasPrefix("@") { t.removeFirst() }
        while t.hasSuffix("/") { t.removeLast() }
        if t.hasSuffix(".git") { t.removeLast(4) }
        return t
    }

    static func isLogin(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 39 && s.allSatisfy(loginChars.contains)
    }

    private static func isRepoName(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 100 && s.allSatisfy(repoChars.contains)
    }

    private static func entries(_ s: String) -> [String] {
        s.split(whereSeparator: separators.contains).map(String.init)
    }

    /// "acme/web, https://github.com/acme/api/pull/3" -> ["acme/web", "acme/api"].
    static func pinned(_ s: String) -> Result {
        var out = Result()
        for raw in entries(s) {
            let parts = clean(raw).split(separator: "/").map(String.init)
            if parts.count >= 2, isLogin(parts[0]), isRepoName(parts[1]) {
                let repo = parts[0] + "/" + parts[1]
                if !out.kept.contains(repo) { out.kept.append(repo) }
            } else {
                out.skipped.append(raw)
            }
        }
        return out
    }

    /// "@acme, acme/web, octocat" -> ["acme", "octocat"]. Anything that is not a valid login is
    /// skipped, because it would be sent to GitHub's search as `user:<value>` and break every refresh.
    static func owners(_ s: String) -> Result {
        var out = Result()
        for raw in entries(s) {
            let owner = clean(raw).split(separator: "/").first.map(String.init) ?? ""
            if isLogin(owner) {
                if !out.kept.contains(owner) { out.kept.append(owner) }
            } else {
                out.skipped.append(raw)
            }
        }
        return out
    }
}

enum Version {
    /// "v1.2.0" is newer than "1.1.9". Missing parts count as 0; suffixes such as "-beta" are ignored.
    static func isNewer(_ tag: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        }
        let a = parts(tag), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// Turns GitHub API JSON into the app's model.
enum Parse {
    static let iso = ISO8601DateFormatter()

    /// Rolling 7 days, UTC timestamp (matches Graphite's count).
    static func mergedSince(now: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: now.addingTimeInterval(-7 * 24 * 3600))
    }

    /// One GraphQL PullRequest node (either fragment).
    static func pr(_ n: [String: Any]) -> PR? {
        guard let id = n["id"] as? String,
              let number = n["number"] as? Int,
              let title = n["title"] as? String,
              let urlStr = n["url"] as? String, let url = URL(string: urlStr),
              let repo = (n["repository"] as? [String: Any])?["nameWithOwner"] as? String
        else { return nil }
        let author = n["author"] as? [String: Any]
        let labels = (((n["labels"] as? [String: Any])?["nodes"]) as? [[String: Any]] ?? [])
            .compactMap { $0["name"] as? String }
        let commitNodes = (((n["commits"] as? [String: Any])?["nodes"]) as? [[String: Any]] ?? []).compactMap { $0["commit"] as? [String: Any] }
        let rollup = commitNodes.last?["statusCheckRollup"] as? [String: Any]   // newest commit
        let commits = commitNodes.compactMap { c -> ReturnedRule.Commit? in
            guard let at = (c["committedDate"] as? String).flatMap({ iso.date(from: $0) }) else { return nil }
            return ReturnedRule.Commit(at: at, parents: (c["parents"] as? [String: Any])?["totalCount"] as? Int ?? 1)
        }
        let authorLogin = author?["login"] as? String ?? "ghost"
        let reviews = (((n["reviews"] as? [String: Any])?["nodes"]) as? [[String: Any]] ?? []).compactMap { r -> ReturnedRule.Review? in
            guard let state = r["state"] as? String,
                  let at = (r["submittedAt"] as? String).flatMap({ iso.date(from: $0) }),
                  let a = r["author"] as? [String: Any], let login = a["login"] as? String else { return nil }
            return ReturnedRule.Review(author: login, isBot: a["__typename"] as? String == "Bot" || login.hasSuffix("[bot]"),
                                       state: state, at: at)
        }
        let pending = (n["reviewRequests"] as? [String: Any])?["totalCount"] as? Int ?? 0
        let ci: CIState
        switch rollup?["state"] as? String {
        case "SUCCESS": ci = .success
        case "FAILURE", "ERROR": ci = .failure
        case "PENDING", "EXPECTED": ci = .pending
        default: ci = .none
        }
        return PR(id: id, number: number, title: title, url: url, repo: repo,
                  isDraft: n["isDraft"] as? Bool ?? false,
                  updatedAt: (n["updatedAt"] as? String).flatMap { iso.date(from: $0) } ?? .distantPast,
                  conflicting: (n["mergeable"] as? String) == "CONFLICTING",
                  reviewDecision: n["reviewDecision"] as? String,
                  ci: ci,
                  author: authorLogin,
                  avatarURL: (author?["avatarUrl"] as? String).flatMap { URL(string: $0) },
                  labels: labels,
                  viewerReview: (n["viewerLatestReview"] as? [String: Any])?["state"] as? String,
                  returnedAt: ReturnedRule.returnedAt(reviews: reviews, prAuthor: authorLogin),
                  lastCommitAt: ReturnedRule.lastCommitAt(commits), pendingRequests: pending)
    }

    /// One REST notification thread.
    static func notification(_ n: [String: Any]) -> InboxItem? {
        guard let id = n["id"] as? String,
              let reason = n["reason"] as? String,
              let subject = n["subject"] as? [String: Any],
              let title = subject["title"] as? String,
              let repoObj = n["repository"] as? [String: Any],
              let repo = repoObj["full_name"] as? String,
              let updated = (n["updated_at"] as? String).flatMap({ iso.date(from: $0) })
        else { return nil }
        let type = subject["type"] as? String ?? ""
        let apiURL = subject["url"] as? String
        let number = apiURL.flatMap { Int($0.split(separator: "/").last ?? "") }
        return InboxItem(id: id, reason: reason, title: title, repo: repo, number: number, type: type,
                         url: htmlURL(apiURL, repo: repo, type: type, number: number),
                         updatedAt: updated, unread: n["unread"] as? Bool ?? false,
                         commentURL: subject["latest_comment_url"] as? String ?? apiURL)
    }

    /// The API gives api.github.com subject URLs; map them to the page a person opens.
    static func htmlURL(_ api: String?, repo: String, type: String, number: Int?) -> URL {
        let base = "https://github.com/\(repo)"
        let fallback = URL(string: "https://github.com/notifications")!
        switch (type, number) {
        case ("PullRequest", let n?): return URL(string: "\(base)/pull/\(n)") ?? fallback
        case ("Issue", let n?): return URL(string: "\(base)/issues/\(n)") ?? fallback
        case ("Discussion", let n?): return URL(string: "\(base)/discussions/\(n)") ?? fallback
        case ("Release", _): return URL(string: "\(base)/releases") ?? fallback
        default: return URL(string: base) ?? fallback
        }
    }

    /// Pinned repos first, then most recently updated.
    static func sorted(_ prs: [PR], pinned: Set<String>) -> [PR] {
        prs.sorted {
            let a = pinned.contains($0.repo.lowercased()), b = pinned.contains($1.repo.lowercased())
            if a != b { return a }
            return $0.updatedAt > $1.updatedAt
        }
    }
}

/// What changed between two polls, as notifications to post.
enum Diff {
    struct Event: Equatable {
        let title: String
        let pr: PR
    }

    /// New review requests and state changes on my own PRs. Only valid when both snapshots came
    /// from the same account and the same owner filter; the Store drops `old` when either changes.
    static func events(old: Snapshot, new: Snapshot) -> [Event] {
        var out: [Event] = []
        let oldReview = Set(old.review.map(\.id))
        for pr in new.review where !oldReview.contains(pr.id) { out.append(Event(title: "Review requested", pr: pr)) }

        let oldMine = Dictionary(old.mine.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for pr in new.mine {
            guard let was = oldMine[pr.id] else { continue }
            if pr.reviewDecision == "CHANGES_REQUESTED", was.reviewDecision != "CHANGES_REQUESTED" { out.append(Event(title: "Changes requested", pr: pr)) }
            if pr.reviewDecision == "APPROVED", was.reviewDecision != "APPROVED" { out.append(Event(title: "Approved", pr: pr)) }
            if pr.ci == .failure, was.ci != .failure { out.append(Event(title: "CI failing", pr: pr)) }
        }
        return out
    }

    /// My PRs that were open last poll and are not in the open list now.
    static func gone(old: Snapshot, new: Snapshot) -> [PR] {
        let newIDs = Set(new.mine.map(\.id))
        return old.mine.filter { !newIDs.contains($0.id) }
    }

    /// `states` maps node id to MERGED / CLOSED / OPEN for the PRs from `gone`.
    static func closed(_ gone: [PR], states: [String: String]) -> [Event] {
        gone.compactMap { pr in
            switch states[pr.id] {
            case "MERGED": return Event(title: "Merged", pr: pr)
            case "CLOSED": return Event(title: "Closed", pr: pr)
            default: return nil
            }
        }
    }

    struct Mention: Equatable {
        let title: String
        let item: InboxItem
    }

    /// Unread mention threads worth an alert:
    /// - a thread that was not in the last poll, or was not a mention then;
    /// - a thread that was read last poll and has moved since (a read thread that shows unread
    ///   again with the same timestamp only means marking it read has not landed yet);
    /// - a thread that was already an unread mention and has a newer reply by a named person.
    ///   GitHub keeps the reason "mention" for every later comment, so without a known person
    ///   (bots, CI, your own comment) this stays quiet.
    static func mentions(old: [InboxItem], new: [InboxItem]) -> [Mention] {
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return new.compactMap { item in
            guard item.unread, item.isMention else { return nil }
            let first = item.reason == "team_mention" ? "Your team was mentioned" : "You were mentioned"
            guard let was = before[item.id] else { return Mention(title: first, item: item) }
            if !was.isMention { return Mention(title: first, item: item) }
            guard item.updatedAt > was.updatedAt else { return nil }
            if !was.unread { return Mention(title: first, item: item) }
            return item.actor == nil ? nil : Mention(title: "New reply where you were mentioned", item: item)
        }
    }
}

/// The text of menu rows.
enum RowText {
    static func age(_ d: Date, now: Date = Date()) -> String {
        let s = max(0, now.timeIntervalSince(d))
        if s < 3600 { return "\(max(1, Int(s / 60)))m" }
        if s < 86400 { return "\(Int(s / 3600))h" }
        return "\(Int(s / 86400))d"
    }

    static func truncate(_ s: String, _ limit: Int) -> String {
        s.count > limit ? String(s.prefix(limit - 1)) + "…" : s
    }

    /// "api #482: Add retry with backoff · CI failing · conflicts · maya · 2h"
    /// Status is spelled out so it works in a plain menu and with VoiceOver.
    static func pr(_ pr: PR, showAuthor: Bool, now: Date = Date()) -> String {
        var t = truncate("\(pr.shortRepo) #\(pr.number): \(pr.title)", 56)
        if pr.ci == .failure { t += " · CI failing" }
        if pr.conflicting { t += " · conflicts" }
        if showAuthor { t += " · " + pr.author }
        if pr.updatedAt != .distantPast { t += " · " + age(pr.updatedAt, now: now) }
        return t
    }

    /// "● api #482: Add retry with backoff… · mentioned you · octocat · 2h"
    static func inbox(_ item: InboxItem, now: Date = Date()) -> String {
        let dot = item.unread ? "● " : "    "
        let t = truncate(item.shortRepo + (item.number.map { " #\($0)" } ?? "") + ": " + item.title, 44)
        let who = item.actor.map { " · " + $0 } ?? ""
        return dot + t + " · " + item.reasonLabel + who + " · " + age(item.updatedAt, now: now)
    }

    /// "Inbox (3 unread, 1 mention)"
    static func inboxHeading(unread: Int, mentions: Int) -> String {
        guard unread > 0 else { return "Inbox" }
        var t = "Inbox (\(unread) unread"
        if mentions > 0 { t += ", \(mentions) " + (mentions == 1 ? "mention" : "mentions") }
        return t + ")"
    }

    static func updated(_ d: Date?, now: Date = Date()) -> String? {
        guard let d else { return nil }
        return now.timeIntervalSince(d) < 60 ? "Updated just now" : "Updated \(age(d, now: now)) ago"
    }

    /// Text next to the menu bar icon. A broken connection must not look like inbox zero.
    static func badge(count: Int, hasError: Bool, signedOut: Bool) -> String? {
        if signedOut { return nil }
        if hasError { return count > 0 ? "\(count) !" : "!" }
        return count > 0 ? "\(count)" : nil
    }

    static func accessibility(count: Int, hasError: Bool, signedOut: Bool) -> String {
        if signedOut { return "PRTray, not signed in" }
        if hasError { return "PRTray, can't reach GitHub" }
        switch count {
        case 0: return "PRTray, nothing needs your attention"
        case 1: return "PRTray, 1 pull request needs your attention"
        default: return "PRTray, \(count) pull requests need your attention"
        }
    }

    /// Feedback line under a Settings field, such as "2 repos pinned" or "Skipped: web".
    static func filterSummary(_ r: Filters.Result, one: String, many: String, empty: String) -> String {
        r.kept.isEmpty ? empty : "\(r.kept.count) " + (r.kept.count == 1 ? one : many)
    }
}
