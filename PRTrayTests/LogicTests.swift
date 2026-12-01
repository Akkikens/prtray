import XCTest

final class FiltersTests: XCTestCase {
    func testPinnedAcceptsWhatPeoplePaste() {
        let r = Filters.pinned("acme/web, @Acme/API; https://github.com/acme/docs/pull/3\nacme/web acme/tools.git")
        XCTAssertEqual(r.kept, ["acme/web", "acme/api", "acme/docs", "acme/tools"])
        XCTAssertEqual(r.skipped, [])
    }

    func testPinnedReportsEntriesWithoutAnOwner() {
        let r = Filters.pinned("web, acme/api, acme/we%b")
        XCTAssertEqual(r.kept, ["acme/api"])
        XCTAssertEqual(r.skipped, ["web", "acme/we%b"])
    }

    func testOwnersAreNormalisedAndDeduplicated() {
        let r = Filters.owners("@acme, acme/web, Octocat https://github.com/acme/")
        XCTAssertEqual(r.kept, ["acme", "octocat"])
        XCTAssertEqual(r.skipped, [])
    }

    // Anything kept is sent to GitHub's search as `user:<value>`, so it must be a plain login.
    func testOwnersSkipValuesThatWouldBreakTheSearch() {
        let r = Filters.owners("acme\"x, is:open, ok-org")
        XCTAssertEqual(r.kept, ["ok-org"])
        XCTAssertEqual(r.skipped, ["acme\"x", "is:open"])
    }

    func testManagedUserLoginsWithAnUnderscoreAreKept() {
        XCTAssertEqual(Filters.owners("mona_acme").kept, ["mona_acme"])
        XCTAssertEqual(Filters.pinned("mona_acme/web").kept, ["mona_acme/web"])
    }

    func testEmptyInput() {
        XCTAssertEqual(Filters.pinned("  , ;"), Filters.Result())
        XCTAssertEqual(Filters.owners(""), Filters.Result())
    }
}

final class VersionTests: XCTestCase {
    func testIsNewer() {
        XCTAssertTrue(Version.isNewer("v1.2.0", than: "1.1.9"))
        XCTAssertTrue(Version.isNewer("1.1.10", than: "1.1.9"))
        XCTAssertTrue(Version.isNewer("v2", than: "1.9.9"))
        XCTAssertTrue(Version.isNewer("1.1.1.1", than: "1.1.1"))
        XCTAssertFalse(Version.isNewer("v1.1.1", than: "1.1.1"))
        XCTAssertFalse(Version.isNewer("1.1", than: "1.1.0"))
        XCTAssertFalse(Version.isNewer("v1.0.9", than: "1.1.0"))
        XCTAssertFalse(Version.isNewer("1.2.0-beta", than: "1.2.0"))
        XCTAssertFalse(Version.isNewer("nonsense", than: "1.0.0"))
    }
}

final class ParseTests: XCTestCase {
    private func json(_ s: String) -> [String: Any] {
        try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any]
    }

    func testFullPullRequestNode() {
        let pr = Parse.pr(json("""
        {"id":"PR_1","number":482,"title":"Add retry","url":"https://github.com/acme/api/pull/482",
         "isDraft":false,"updatedAt":"2026-10-27T10:00:00Z","mergeable":"CONFLICTING","reviewDecision":"CHANGES_REQUESTED",
         "viewerLatestReview":null,"repository":{"nameWithOwner":"acme/api"},
         "author":{"login":"me","avatarUrl":"https://avatars.githubusercontent.com/u/1"},
         "labels":{"nodes":[{"name":"Merge Queue"},{"name":"status:ready"}]},
         "reviewRequests":{"totalCount":0},
         "reviews":{"nodes":[
           {"state":"CHANGES_REQUESTED","submittedAt":"2026-10-26T12:00:00Z","author":{"login":"bob","__typename":"User"}},
           {"state":"COMMENTED","submittedAt":"2026-10-26T13:00:00Z","author":{"login":"ci[bot]","__typename":"Bot"}}]},
         "commits":{"nodes":[
           {"commit":{"committedDate":"2026-10-25T12:00:00Z","parents":{"totalCount":1},"statusCheckRollup":{"state":"SUCCESS"}}},
           {"commit":{"committedDate":"2026-10-27T09:00:00Z","parents":{"totalCount":2},"statusCheckRollup":{"state":"FAILURE"}}}]}}
        """))
        XCTAssertNotNil(pr)
        XCTAssertEqual(pr?.shortRepo, "api")
        XCTAssertEqual(pr?.conflicting, true)
        XCTAssertEqual(pr?.ci, .failure, "CI comes from the newest commit")
        XCTAssertEqual(pr?.inMergeQueue, true)
        XCTAssertEqual(pr?.statusLabels, ["status:ready"])
        XCTAssertEqual(pr?.returnedAt, Parse.iso.date(from: "2026-10-26T12:00:00Z"), "bot reviews are ignored")
        XCTAssertEqual(pr?.lastCommitAt, Parse.iso.date(from: "2026-10-25T12:00:00Z"), "merge commits are ignored")
        XCTAssertEqual(pr?.isReturned, true)
    }

    func testLightNodeAndMissingAuthor() {
        let pr = Parse.pr(json("""
        {"id":"PR_2","number":7,"title":"T","url":"https://github.com/acme/web/pull/7","repository":{"nameWithOwner":"acme/web"},"author":null}
        """))
        XCTAssertEqual(pr?.author, "ghost")
        XCTAssertEqual(pr?.ci, CIState.none)
        XCTAssertEqual(pr?.conflicting, false)
        XCTAssertEqual(pr?.updatedAt, .distantPast)
        XCTAssertNil(pr?.avatarURL)
    }

    func testNodeWithoutRequiredFieldsIsDropped() {
        XCTAssertNil(Parse.pr(json(#"{"id":"PR_3","title":"no number","url":"https://github.com/a/b/pull/1"}"#)))
        XCTAssertNil(Parse.pr(json("{}")))
    }

    func testNotificationThread() {
        let item = Parse.notification(json("""
        {"id":"99","reason":"mention","unread":true,"updated_at":"2026-10-27T10:00:00Z",
         "repository":{"full_name":"acme/api"},
         "subject":{"title":"Add retry","type":"PullRequest",
                    "url":"https://api.github.com/repos/acme/api/pulls/482",
                    "latest_comment_url":"https://api.github.com/repos/acme/api/issues/comments/5"}}
        """))
        XCTAssertEqual(item?.number, 482)
        XCTAssertEqual(item?.url.absoluteString, "https://github.com/acme/api/pull/482")
        XCTAssertEqual(item?.commentURL, "https://api.github.com/repos/acme/api/issues/comments/5")
        XCTAssertEqual(item?.unread, true)
        XCTAssertEqual(item?.isMention, true)
        XCTAssertEqual(item?.isDirected, true)
    }

    func testNotificationWithoutSubjectURLFallsBackToTheRepo() {
        let item = Parse.notification(json("""
        {"id":"1","reason":"subscribed","updated_at":"2026-10-27T10:00:00Z","repository":{"full_name":"acme/api"},
         "subject":{"title":"CI","type":"CheckSuite"}}
        """))
        XCTAssertEqual(item?.url.absoluteString, "https://github.com/acme/api")
        XCTAssertNil(item?.number)
        XCTAssertNil(item?.commentURL)
        XCTAssertEqual(item?.unread, false)
        XCTAssertNil(Parse.notification(json(#"{"id":"1","reason":"mention"}"#)))
    }

    func testHTMLURL() {
        XCTAssertEqual(Parse.htmlURL(nil, repo: "a/b", type: "Issue", number: 3).absoluteString, "https://github.com/a/b/issues/3")
        XCTAssertEqual(Parse.htmlURL(nil, repo: "a/b", type: "Discussion", number: 4).absoluteString, "https://github.com/a/b/discussions/4")
        XCTAssertEqual(Parse.htmlURL(nil, repo: "a/b", type: "Release", number: nil).absoluteString, "https://github.com/a/b/releases")
        XCTAssertEqual(Parse.htmlURL(nil, repo: "a/b", type: "PullRequest", number: nil).absoluteString, "https://github.com/a/b")
    }

    func testMergedSinceIsSevenDaysBack() {
        let now = Parse.iso.date(from: "2026-10-27T10:00:00Z")!
        XCTAssertEqual(Parse.mergedSince(now: now), "2026-10-20T10:00:00Z")
    }
}

/// Builders shared by the diff and row tests.
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func pr(_ id: String, repo: String = "acme/api", title: String = "Title", author: String = "me", decision: String? = nil,
                ci: CIState = .success, conflicting: Bool = false, updated: TimeInterval = 0) -> PR {
    PR(id: id, number: 1, title: title, url: URL(string: "https://github.com/\(repo)/pull/1")!, repo: repo,
       isDraft: false, updatedAt: t0.addingTimeInterval(updated), conflicting: conflicting, reviewDecision: decision,
       ci: ci, author: author, avatarURL: nil, labels: [], viewerReview: nil)
}

private func snap(review: [PR] = [], mine: [PR] = []) -> Snapshot {
    var s = Snapshot()
    s.sections[.review] = SectionData(count: review.count, prs: review)
    s.mine = mine
    return s
}

private func item(_ id: String, _ reason: String = "mention", unread: Bool = true, at: TimeInterval = 0, actor: String? = nil,
                  title: String = "Title") -> InboxItem {
    InboxItem(id: id, reason: reason, title: title, repo: "acme/api", number: 5, type: "PullRequest",
              url: URL(string: "https://github.com/acme/api/pull/5")!, updatedAt: t0.addingTimeInterval(at), unread: unread, actor: actor)
}

final class DiffTests: XCTestCase {
    func testNewReviewRequestIsAnnouncedOnce() {
        let old = snap(review: [pr("a")])
        let new = snap(review: [pr("a"), pr("b")])
        XCTAssertEqual(Diff.events(old: old, new: new).map(\.title), ["Review requested"])
        XCTAssertEqual(Diff.events(old: new, new: new), [])
    }

    func testStateChangesOnMyPRs() {
        let old = snap(mine: [pr("a"), pr("b", decision: "CHANGES_REQUESTED"), pr("c", ci: .pending), pr("d", decision: "APPROVED", ci: .failure)])
        let new = snap(mine: [pr("a", decision: "CHANGES_REQUESTED"), pr("b", decision: "APPROVED"), pr("c", ci: .failure),
                              pr("d", decision: "APPROVED", ci: .failure), pr("e", decision: "APPROVED", ci: .failure)])
        let events = Diff.events(old: old, new: new)
        XCTAssertEqual(events.map(\.title), ["Changes requested", "Approved", "CI failing"])
        XCTAssertEqual(events.map(\.pr.id), ["a", "b", "c"], "unchanged PRs and PRs first seen this poll are quiet")
    }

    func testGoneAndClosed() {
        let old = snap(mine: [pr("a"), pr("b"), pr("c"), pr("d")])
        let new = snap(mine: [pr("a")])
        let gone = Diff.gone(old: old, new: new)
        XCTAssertEqual(gone.map(\.id), ["b", "c", "d"])
        let events = Diff.closed(gone, states: ["b": "MERGED", "c": "CLOSED", "d": "OPEN"])
        XCTAssertEqual(events.map(\.title), ["Merged", "Closed"], "still open (filtered out) or unknown says nothing")
        XCTAssertEqual(Diff.closed(gone, states: [:]), [])
    }

    func testFirstMentionOnANewThread() {
        let m = Diff.mentions(old: [], new: [item("1"), item("2", "team_mention"), item("3", "comment"), item("4", unread: false)])
        XCTAssertEqual(m.map(\.title), ["You were mentioned", "Your team was mentioned"])
    }

    func testThreadThatBecomesAMention() {
        let m = Diff.mentions(old: [item("1", "comment", unread: true)], new: [item("1", "mention", unread: true, at: 60)])
        XCTAssertEqual(m.map(\.title), ["You were mentioned"])
    }

    func testUnchangedUnreadMentionIsQuiet() {
        XCTAssertEqual(Diff.mentions(old: [item("1")], new: [item("1")]), [])
    }

    // The defect: a second mention on a thread you had not read yet was never announced.
    func testNewReplyOnAnUnreadMentionByAPerson() {
        let m = Diff.mentions(old: [item("1")], new: [item("1", at: 120, actor: "octocat")])
        XCTAssertEqual(m.map(\.title), ["New reply where you were mentioned"])
    }

    // GitHub keeps the reason "mention" for every later comment, so a bot or CI bump stays quiet.
    func testActivityWithNoKnownPersonOnAnUnreadMentionIsQuiet() {
        XCTAssertEqual(Diff.mentions(old: [item("1")], new: [item("1", at: 120)]), [])
    }

    func testReadThreadMentionedAgain() {
        let m = Diff.mentions(old: [item("1", unread: false)], new: [item("1", unread: true, at: 300)])
        XCTAssertEqual(m.map(\.title), ["You were mentioned"])
    }

    // Opened in PRTray (shown read locally) but GitHub has not recorded it yet: same timestamp, no alert.
    func testReadThreadShownUnreadAgainWithoutMovingIsQuiet() {
        XCTAssertEqual(Diff.mentions(old: [item("1", unread: false)], new: [item("1", unread: true)]), [])
    }
}

final class RowTextTests: XCTestCase {
    func testAge() {
        XCTAssertEqual(RowText.age(t0, now: t0), "1m")
        XCTAssertEqual(RowText.age(t0, now: t0.addingTimeInterval(59 * 60)), "59m")
        XCTAssertEqual(RowText.age(t0, now: t0.addingTimeInterval(3 * 3600)), "3h")
        XCTAssertEqual(RowText.age(t0, now: t0.addingTimeInterval(49 * 3600)), "2d")
        XCTAssertEqual(RowText.age(t0, now: t0.addingTimeInterval(-10)), "1m", "clock skew never shows a negative age")
    }

    func testPRRowNamesRepoStatusAuthorAndAge() {
        let now = t0.addingTimeInterval(2 * 3600)
        XCTAssertEqual(RowText.pr(pr("a", title: "Add retry"), showAuthor: false, now: now), "api #1: Add retry · 2h")
        XCTAssertEqual(RowText.pr(pr("a", title: "Add retry", author: "maya", ci: .failure, conflicting: true), showAuthor: true, now: now),
                       "api #1: Add retry · CI failing · conflicts · maya · 2h")
    }

    func testPRRowTruncatesLongTitlesButKeepsStatus() {
        let row = RowText.pr(pr("a", title: String(repeating: "x", count: 100), ci: .failure), showAuthor: false, now: t0)
        XCTAssertTrue(row.hasSuffix("… · CI failing · 1m"))
        XCTAssertEqual(row.components(separatedBy: " · ")[0].count, 56)
    }

    func testInboxRow() {
        let now = t0.addingTimeInterval(7200)
        XCTAssertEqual(RowText.inbox(item("1", actor: "octocat"), now: now), "● api #5: Title · mentioned you · octocat · 2h")
        XCTAssertEqual(RowText.inbox(item("1", "comment", unread: false), now: now), "    api #5: Title · comment · 2h")
    }

    func testInboxHeadingHasNoDashes() {
        XCTAssertEqual(RowText.inboxHeading(unread: 0, mentions: 0), "Inbox")
        XCTAssertEqual(RowText.inboxHeading(unread: 3, mentions: 0), "Inbox (3 unread)")
        XCTAssertEqual(RowText.inboxHeading(unread: 3, mentions: 1), "Inbox (3 unread, 1 mention)")
        XCTAssertEqual(RowText.inboxHeading(unread: 3, mentions: 2), "Inbox (3 unread, 2 mentions)")
    }

    func testUpdatedLine() {
        XCTAssertNil(RowText.updated(nil))
        XCTAssertEqual(RowText.updated(t0, now: t0.addingTimeInterval(20)), "Updated just now")
        XCTAssertEqual(RowText.updated(t0, now: t0.addingTimeInterval(180)), "Updated 3m ago")
    }

    // A rejected token or an unreachable GitHub must not look like inbox zero.
    func testBadge() {
        XCTAssertNil(RowText.badge(count: 0, hasError: false, signedOut: false))
        XCTAssertEqual(RowText.badge(count: 4, hasError: false, signedOut: false), "4")
        XCTAssertEqual(RowText.badge(count: 0, hasError: true, signedOut: false), "!")
        XCTAssertEqual(RowText.badge(count: 4, hasError: true, signedOut: false), "4 !")
        XCTAssertNil(RowText.badge(count: 4, hasError: true, signedOut: true))
        XCTAssertEqual(RowText.accessibility(count: 1, hasError: false, signedOut: false), "PRTray, 1 pull request needs your attention")
        XCTAssertEqual(RowText.accessibility(count: 0, hasError: true, signedOut: true), "PRTray, not signed in")
    }

    func testFilterSummary() {
        XCTAssertEqual(RowText.filterSummary(Filters.pinned("a/b"), one: "repo pinned", many: "repos pinned", empty: "No repos pinned"), "1 repo pinned")
        XCTAssertEqual(RowText.filterSummary(Filters.pinned("a/b, c/d"), one: "repo pinned", many: "repos pinned", empty: "No repos pinned"), "2 repos pinned")
        XCTAssertEqual(RowText.filterSummary(Filters.pinned("web"), one: "repo pinned", many: "repos pinned", empty: "No repos pinned"), "No repos pinned")
    }
}

final class ModelTests: XCTestCase {
    func testSortedPutsPinnedReposFirstThenNewest() {
        let prs = [pr("old", repo: "acme/web", updated: 0), pr("new", repo: "acme/web", updated: 100),
                   pr("pinned", repo: "Acme/API", updated: -500)]
        XCTAssertEqual(Parse.sorted(prs, pinned: ["acme/api"]).map(\.id), ["pinned", "new", "old"])
        XCTAssertEqual(Parse.sorted(prs, pinned: []).map(\.id), ["new", "old", "pinned"])
    }

    func testInboxGroupsByDayNewestFirst() {
        let cal = Calendar.current
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: t0)!
        let items = [
            InboxItem(id: "a", reason: "mention", title: "", repo: "a/b", number: nil, type: "", url: URL(string: "https://github.com")!, updatedAt: noon, unread: true),
            InboxItem(id: "b", reason: "mention", title: "", repo: "a/b", number: nil, type: "", url: URL(string: "https://github.com")!, updatedAt: noon.addingTimeInterval(600), unread: true),
            InboxItem(id: "c", reason: "mention", title: "", repo: "a/b", number: nil, type: "", url: URL(string: "https://github.com")!, updatedAt: noon.addingTimeInterval(-86400), unread: true),
        ]
        let days = InboxDay.group(items)
        XCTAssertEqual(days.map { $0.items.map(\.id) }, [["b", "a"], ["c"]])
    }

    func testAttentionCountIsReviewPlusReturned() {
        var s = Snapshot()
        s.sections[.review] = SectionData(count: 3, prs: [])
        s.sections[.returned] = SectionData(count: 2, prs: [])
        s.sections[.approved] = SectionData(count: 9, prs: [])
        XCTAssertEqual(s.attentionCount, 5)
    }

    func testOwnerFilterIsAppendedToEverySearch() {
        XCTAssertTrue(SectionID.review.searchQuery(owners: ["acme", "octocat"]).hasSuffix(" user:acme user:octocat"))
        XCTAssertNotNil(SectionID.review.seeAllURL(owners: ["acme"]))
        XCTAssertEqual(SectionID.allCases.filter(\.showsAuthor), [.review, .merging, .waitingAuthor])
    }

    func testErrorMessagesAreShortAndPlain() {
        XCTAssertEqual(LoadError.api("HTTP 403: API rate limit exceeded for user ID 1.").userMessage, "GitHub rate limit reached. PRTray will retry shortly.")
        XCTAssertEqual(LoadError.api("HTTP 502").userMessage, "GitHub is having trouble. PRTray will retry shortly.")
        XCTAssertEqual(LoadError.offline("The Internet connection appears to be offline.").userMessage, "Can't reach GitHub. Showing the last results.")
        XCTAssertLessThanOrEqual(LoadError.api(String(repeating: "x", count: 300)).userMessage.count, 68)
        XCTAssertTrue(LoadError.noToken.needsSignIn)
        XCTAssertTrue(LoadError.unauthorized.needsSignIn)
        XCTAssertFalse(LoadError.offline("x").needsSignIn)
    }
}
