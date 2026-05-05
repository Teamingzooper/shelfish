import Foundation
import SwiftData
import UniformTypeIdentifiers

enum StashedItemKind: String, Codable, Sendable {
    case file       // anything not specifically classified — opens via NSWorkspace
    case folder
    case image      // raster image (file or pasted bytes saved as a file)
    case text       // plain or rich text snippet
    case url        // http/https/etc. — stored as `textContent`
    case color      // hex code stored as `textContent`
}

@Model
final class StashedItem {
    @Attribute(.unique) var id: UUID
    var dateAdded: Date
    var kindRaw: String
    var displayName: String
    /// Original location of the file at the moment it was dropped, for reference.
    var originalPath: String?
    /// Path to our managed copy under `~/Library/Application Support/Shelfish/Temp/`.
    var managedPath: String?
    /// For text/url/color items.
    var textContent: String?
    /// UTI string for files; helpful for icons & Quick Look.
    var uti: String?
    /// Higher = closer to the top. New items get position = (current max) + 1.
    /// Default 0 for lightweight migration of existing rows.
    var position: Int = 0
    /// Pinned items are exempt from ShelfLifeManager auto-cleanup.
    var isPinned: Bool = false

    init(
        id: UUID = UUID(),
        dateAdded: Date = Date(),
        kind: StashedItemKind,
        displayName: String,
        originalPath: String? = nil,
        managedPath: String? = nil,
        textContent: String? = nil,
        uti: String? = nil,
        position: Int = 0,
        isPinned: Bool = false
    ) {
        self.id = id
        self.dateAdded = dateAdded
        self.kindRaw = kind.rawValue
        self.displayName = displayName
        self.originalPath = originalPath
        self.managedPath = managedPath
        self.textContent = textContent
        self.uti = uti
        self.position = position
        self.isPinned = isPinned
    }

    var kind: StashedItemKind {
        get { StashedItemKind(rawValue: kindRaw) ?? .file }
        set { kindRaw = newValue.rawValue }
    }

    /// The on-disk URL for items that have one (files, folders, images-as-files).
    var managedURL: URL? {
        guard let p = managedPath else { return nil }
        return URL(fileURLWithPath: p)
    }
}
