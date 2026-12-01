import SwiftUI
import AppKit

/// Small helper that shows SwiftUI views in plain windows (the app has no Dock icon).
@MainActor
enum Windows {
    private static var open: [String: NSWindow] = [:]

    static func isOpen(_ key: String) -> Bool { open[key] != nil }

    static func focus(_ key: String) {
        open[key]?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func show<V: View>(_ key: String, title: String, onClose: (() -> Void)? = nil, @ViewBuilder _ content: () -> V) {
        if open[key] != nil {
            focus(key)
            return
        }
        let w = NSWindow(contentViewController: NSHostingController(rootView: content()))
        w.title = title
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        let obs = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            MainActor.assumeIsolated {
                open[key] = nil
                onClose?()
            }
        }
        _ = obs
        open[key] = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func close(_ key: String) { open[key]?.close() }
}

struct SignInView: View {
    let flow: DeviceFlow
    @State private var copied = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.triangle.pull").font(.system(size: 28)).accessibilityHidden(true)
            Text("Sign in to GitHub").font(.headline)
            switch flow.phase {
            case .starting:
                ProgressView().controlSize(.small)
                Text("Requesting a code…").foregroundStyle(.secondary)
            case .waiting:
                Text("Enter this code on github.com to authorize PRTray:")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text(flow.userCode)
                    .font(.system(size: 30, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
                    // Read letter by letter, not as one word.
                    .accessibilityLabel("Code: " + flow.userCode.map(String.init).joined(separator: " "))
                Button(copied ? "Copied. Paste it on github.com" : "Copy code & open github.com/login/device") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(flow.userCode, forType: .string)
                    NSWorkspace.shared.open(flow.verificationURL)
                    copied = true
                }
                .keyboardShortcut(.defaultAction)
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for authorization…").foregroundStyle(.secondary)
                }
                Text("PRTray asks for the repo and read:org scopes so it can list pull requests and notifications in private repos. It only reads them, and marks notifications as read when you ask. Your token stays in the macOS Keychain. The code expires in 15 minutes.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            case .done:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(.green).accessibilityHidden(true)
                Text("Signed in. Loading your pull requests…").foregroundStyle(.secondary)
            case .failed(let msg):
                Text(msg).foregroundStyle(.red).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if flow.canRetry { Button("Try again") { copied = false; flow.start() } }
            }
            if flow.phase != .done {
                Button("Cancel") { Windows.close("signin") }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 380)
    }
}

struct SettingsView: View {
    let store: Store
    @State private var text = ""
    @State private var owners = ""

    private var pinnedResult: Filters.Result { Filters.pinned(text) }
    private var ownersResult: Filters.Result { Filters.owners(owners) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pinned repos").font(.headline)
            Text("Comma-separated owner/name list. PRs from these repos sort first in each section.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("acme/web, acme/api", text: $text, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            feedback(pinnedResult, one: "repo pinned", many: "repos pinned", empty: "No repos pinned", hint: "use owner/name")
            Text("Only these owners (optional)").font(.headline).padding(.top, 6)
            Text("Comma-separated users or organizations. Leave empty to show PRs from every repo.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("acme, octocat", text: $owners).textFieldStyle(.roundedBorder)
            feedback(ownersResult, one: "owner", many: "owners", empty: "Showing every owner", hint: "use a user or organization name")
            HStack {
                Spacer()
                Button("Cancel") { Windows.close("settings") }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    // Save the cleaned-up lists, so what is stored is what is used.
                    store.saveFilters(pinned: pinnedResult.kept.joined(separator: ", "),
                                      owners: ownersResult.kept.joined(separator: ", "))
                    Windows.close("settings")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear { text = store.pinnedRepos; owners = store.ownersFilter }
    }

    /// What will be saved, and what will be dropped and why, instead of dropping it silently.
    @ViewBuilder
    private func feedback(_ r: Filters.Result, one: String, many: String, empty: String, hint: String) -> some View {
        Text(RowText.filterSummary(r, one: one, many: many, empty: empty))
            .font(.caption).foregroundStyle(.secondary)
        if !r.skipped.isEmpty {
            Text("Skipped: " + r.skipped.joined(separator: ", ") + " (\(hint))")
                .font(.caption).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
