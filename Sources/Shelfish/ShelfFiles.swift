import Foundation

/// Centralizes all the on-disk locations we use:
///   ~/Library/Application Support/Shelfish/
///     ├── Shelfish.store        (SwiftData)
///     └── Temp/                 (managed copies of dropped files)
enum ShelfFiles {

    static var supportDirectory: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
        return base.appendingPathComponent("Shelfish", isDirectory: true)
    }

    static var tempDirectory: URL {
        supportDirectory.appendingPathComponent("Temp", isDirectory: true)
    }

    static var storeURL: URL {
        supportDirectory.appendingPathComponent("Shelfish.store")
    }

    static func bootstrap() {
        let fm = FileManager.default
        try? fm.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    /// Copy a source URL into our managed temp directory, returning the final
    /// destination URL. Names collide gracefully ("file.txt" → "file 2.txt").
    static func copyIntoManaged(source: URL) throws -> URL {
        bootstrap()
        let fm = FileManager.default

        let originalName = source.lastPathComponent
        var destination = tempDirectory.appendingPathComponent(originalName)
        var counter = 2
        while fm.fileExists(atPath: destination.path) {
            let stem = (originalName as NSString).deletingPathExtension
            let ext = (originalName as NSString).pathExtension
            let candidate = ext.isEmpty
                ? "\(stem) \(counter)"
                : "\(stem) \(counter).\(ext)"
            destination = tempDirectory.appendingPathComponent(candidate)
            counter += 1
        }

        try fm.copyItem(at: source, to: destination)
        return destination
    }

    /// Best-effort delete. Used by ShelfLifeManager when items expire.
    static func deleteManagedFile(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
