import Foundation

/// Where the files go: a folder the person chose, in iCloud Drive or elsewhere, or else the app's
/// own folder, which the Files app shows.
struct Folder: Sendable {
    private static let key = "folder"

    enum Problem: Error { case gone }

    static var isChosen: Bool { UserDefaults.standard.data(forKey: key) != nil }

    static func choose(_ url: URL) throws {
        guard url.startAccessingSecurityScopedResource() else { throw Problem.gone }
        defer { url.stopAccessingSecurityScopedResource() }
        UserDefaults.standard.set(try url.bookmarkData(), forKey: key)
    }

    static func forget() { UserDefaults.standard.removeObject(forKey: key) }

    let root: URL
    private let scoped: Bool

    /// Ready to write in. Call `close()` at the end. It throws when the chosen folder is gone, rather
    /// than write somewhere the person does not look.
    static func open() throws -> Folder {
        guard let bookmark = UserDefaults.standard.data(forKey: key) else {
            return Folder(root: URL.documentsDirectory, scoped: false)
        }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        guard url.startAccessingSecurityScopedResource() else { throw Problem.gone }
        if stale, let fresh = try? url.bookmarkData() { UserDefaults.standard.set(fresh, forKey: key) }
        return Folder(root: url, scoped: true)
    }

    func close() { if scoped { root.stopAccessingSecurityScopedResource() } }

    /// Writes only when the bytes are new. Returns true when it wrote.
    @discardableResult
    func write(_ data: Data, to path: String) throws -> Bool {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var problem: NSError?, failure: Error?, wrote = false
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &problem) { url in
            do {
                if let old = try? Data(contentsOf: url), old == data { return }
                try data.write(to: url, options: .atomic)
                wrote = true
            } catch { failure = error }
        }
        if let error = failure ?? problem { throw error }
        return wrote
    }

    func remove(_ path: String) throws {
        let url = root.appending(path: path)
        var problem: NSError?, failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &problem) { url in
            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {} catch { failure = error }
        }
        if let error = failure ?? problem { throw error }
    }
}
