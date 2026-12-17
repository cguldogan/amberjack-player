import AppKit
import UniformTypeIdentifiers

/// Making Amberjack the app that opens audio files from Finder. This only
/// ever happens when the user chooses it from the menu, never by itself.
enum DefaultPlayer {
    /// The two things asked of macOS. Replaceable, so that tests do not
    /// change which apps open files on the Mac they run on.
    struct Workspace {
        /// Makes the app at the address the one that opens files of the type.
        var setDefault: @MainActor (_ app: URL, _ type: UTType) async throws -> Void
        /// The app that opens files of the type now.
        var defaultApp: @MainActor (_ type: UTType) -> URL?

        static let system = Workspace(
            setDefault: { app, type in try await NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type) },
            defaultApp: { type in NSWorkspace.shared.urlForApplication(toOpen: type) }
        )
    }

    /// The kinds of file to become the default for, by file extension: the
    /// common formats macOS decodes, and M3U playlists. macOS keeps a default
    /// app per concrete type, so asking for "all audio" changes nothing.
    /// Rarer formats, which not every version of macOS decodes, are left out,
    /// as are audiobooks and ringtones, which belong to other apps.
    static let fileExtensions = ["mp3", "m4a", "aac", "flac", "wav", "aiff", "aifc", "caf", "au", "m3u"]

    /// The types macOS gives files with those extensions.
    static var types: [UTType] {
        var types: [UTType] = []
        for type in fileExtensions.compactMap({ UTType(filenameExtension: $0) })
        where type.isDeclared && !types.contains(type) {
            types.append(type)
        }
        return types
    }

    /// How it went, type by type.
    struct Outcome: Equatable {
        struct Failure: Equatable {
            var type: UTType
            var reason: String
        }

        var changed: [UTType] = []
        var failed: [Failure] = []
    }

    /// Asks macOS, one type at a time, to open files of the given types with
    /// the app at the address. A type only counts as changed when macOS then
    /// names that app as the default, since the user can decline the change.
    @MainActor
    static func makeDefault(app: URL, types: [UTType], workspace: Workspace) async -> Outcome {
        var outcome = Outcome()
        for type in types {
            do {
                try await workspace.setDefault(app, type)
            } catch {
                outcome.failed.append(.init(type: type, reason: error.localizedDescription))
                continue
            }
            if let now = workspace.defaultApp(type), isSameApp(now, app) {
                outcome.changed.append(type)
            } else {
                outcome.failed.append(.init(type: type, reason: "macOS did not make the change."))
            }
        }
        return outcome
    }

    /// The text that tells the user how it went.
    static func summary(of outcome: Outcome) -> (message: String, detail: String) {
        let changed = list(outcome.changed.map(name))
        let reasons = outcome.failed.map { "\(name($0.type)): \($0.reason)" }.joined(separator: "\n")
        let undo = "To change one back, select a file in Finder, choose File → Get Info, pick another app under Open With and click Change All."
        if outcome.failed.isEmpty {
            guard !outcome.changed.isEmpty else {
                return ("Amberjack could not be made the default player.", "macOS knows none of its file types.")
            }
            return ("Amberjack is now the default player.", "It opens \(changed) files from Finder. \(undo)")
        }
        if outcome.changed.isEmpty {
            return ("Amberjack could not be made the default player.", "Nothing was changed.\n\n\(reasons)")
        }
        return (
            "Amberjack is now the default player for some file types only.",
            "It opens \(changed) files from Finder. \(undo)\n\nThese were not changed:\n\(reasons)"
        )
    }

    /// The menu command: makes this copy of Amberjack the default for
    /// `types` and shows how it went.
    @MainActor
    static func makeDefault() {
        Task {
            let outcome = await makeDefault(app: Bundle.main.bundleURL, types: types, workspace: .system)
            let summary = summary(of: outcome)
            let alert = NSAlert()
            alert.alertStyle = outcome.failed.isEmpty && !outcome.changed.isEmpty ? .informational : .warning
            alert.messageText = summary.message
            alert.informativeText = summary.detail
            alert.runModal()
        }
    }

    /// A type as the user knows it: its file extension in capitals.
    static func name(_ type: UTType) -> String {
        type.preferredFilenameExtension?.uppercased() ?? type.localizedDescription ?? type.identifier
    }

    /// "A", "A and B", "A, B and C".
    private static func list(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// Whether two addresses are the same app. Another copy of the app counts
    /// as the same: macOS remembers the app, not where it is.
    private static func isSameApp(_ one: URL, _ other: URL) -> Bool {
        if one.standardizedFileURL.path == other.standardizedFileURL.path { return true }
        guard let identifier = Bundle(url: one)?.bundleIdentifier else { return false }
        return identifier == Bundle(url: other)?.bundleIdentifier
    }
}
