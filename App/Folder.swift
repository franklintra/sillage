import Foundation

/// Where the files go: a folder the person chose, in iCloud Drive or elsewhere. Until then, they wait
/// in the app, where the Files app does not show them.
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
            return own
        }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        guard url.startAccessingSecurityScopedResource() else { throw Problem.gone }
        if stale, let fresh = try? url.bookmarkData() { UserDefaults.standard.set(fresh, forKey: key) }
        return Folder(root: url, scoped: true)
    }

    func close() { if scoped { root.stopAccessingSecurityScopedResource() } }

    /// Where the files wait until the person chooses a folder.
    static let own = Folder(root: URL.applicationSupportDirectory.appending(path: "Waiting"), scoped: false)
    /// Where version 0.1 kept them, in sight of the Files app.
    static let former = Folder(root: URL.documentsDirectory, scoped: false)
    var isOwn: Bool { !scoped }

    /// It never reads the old file: one that is only in iCloud would be downloaded for nothing.
    func write(_ data: Data, to path: String) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var problem: NSError?, failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &problem) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let error = failure ?? problem { throw error }
    }

    /// nil when there is no such file. One that is only in iCloud is downloaded, so ask only for a file that is about to change.
    func read(_ path: String) throws -> Data? {
        var problem: NSError?, result: Result<Data?, Error> = .success(nil)
        NSFileCoordinator().coordinate(readingItemAt: root.appending(path: path), options: [], error: &problem) { url in
            result = Result { do { return try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile { return nil } }
        }
        if let problem { throw problem }
        return try result.get()
    }

    enum Copy { case elsewhere, uploading, freed }

    /// Removes the copy on the phone of a file that iCloud has. The file itself stays in iCloud.
    func free(_ path: String) -> Copy {
        var url = root.appending(path: path)
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true else { return .elsewhere }
        if values.ubiquitousItemDownloadingStatus == .notDownloaded { return .freed }
        guard values.ubiquitousItemIsUploaded == true else { return .uploading }
        return (try? FileManager.default.evictUbiquitousItem(at: url)) == nil ? .uploading : .freed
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
