import AppKit
import SwiftData
import UniformTypeIdentifiers

/// Single chokepoint for turning whatever-the-user-just-dropped into StashedItems.
/// Both the menu-bar view (NSPasteboard) and the SwiftUI popover (NSItemProvider)
/// route through here, so the storage rules live in one place.
@MainActor
final class ItemImporter {
    private let viewModel: ShelfViewModel

    init(viewModel: ShelfViewModel) {
        self.viewModel = viewModel
    }

    // MARK: - NSPasteboard entrypoint (used by the status-item NSView)

    @discardableResult
    func importItems(from pasteboard: NSPasteboard) -> Bool {
        var anyImported = false

        let availableTypes = pasteboard.types?.map(\.rawValue).joined(separator: ", ") ?? "<nil>"
        NSLog("Shelfish: drop received with types: %@", availableTypes)

        // 1. URLs — both file:// and http(s)://. Distinguish by isFileURL.
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty {
            NSLog("Shelfish: read %d URL(s) from pasteboard", urls.count)
            for url in urls {
                if url.isFileURL {
                    if importFile(at: url) { anyImported = true }
                } else {
                    if importWebURL(url) { anyImported = true }
                }
            }
            // If we got URLs we trust them and skip text fallback,
            // because NSPasteboard often duplicates a URL as plain text.
            if anyImported { return true }
        }

        // 2. RTF (preserve formatting where possible).
        if let rtfData = pasteboard.data(forType: .rtf),
           let attr = NSAttributedString(rtf: rtfData, documentAttributes: nil) {
            let plain = attr.string
            if !plain.isEmpty {
                importStringSnippet(plain)
                anyImported = true
                return true
            }
        }

        // 3. Plain text (might be a hex code, might be free text).
        if let strings = pasteboard.readObjects(forClasses: [NSString.self]) as? [String] {
            for s in strings where !s.isEmpty {
                importStringSnippet(s)
                anyImported = true
            }
            if anyImported { return true }
        }

        // 4. Images dragged as raw bitmap data (Photos, screenshots, etc.).
        if let tiff = pasteboard.data(forType: .tiff) {
            if importImageData(tiff, fileExtension: "tiff") { anyImported = true }
        } else if let png = pasteboard.data(forType: .png) {
            if importImageData(png, fileExtension: "png") { anyImported = true }
        }

        // 5. Pure NSColor (some design apps drop colors this way).
        if let color = NSColor(from: pasteboard) {
            importColor(color)
            anyImported = true
        }

        return anyImported
    }

    // MARK: - NSItemProvider entrypoint (used by SwiftUI .onDrop inside the popover)

    @discardableResult
    func importItems(providers: [NSItemProvider]) -> Bool {
        NSLog("Shelfish: importItems(providers:) called with %d provider(s)", providers.count)
        var anyImported = false
        for (i, provider) in providers.enumerated() {
            let types = provider.registeredTypeIdentifiers.joined(separator: ", ")
            NSLog("Shelfish:   provider %d types: %@", i, types)

            // Skip drops that originated from our own shelf (user dragged a
            // tile around inside the popover and released — would otherwise
            // create a duplicate item).
            if provider.hasItemConformingToTypeIdentifier(shelfishInternalDragType) {
                NSLog("Shelfish:   provider %d is a self-drag, ignoring", i)
                continue
            }

            if importProvider(provider) { anyImported = true }
        }
        return anyImported
    }

    private func importProvider(_ provider: NSItemProvider) -> Bool {
        // 1. File URL (Finder, most app drags) — most reliable, preserves filename.
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            loadAsFile(provider: provider, identifier: UTType.fileURL.identifier)
            return true
        }
        // 2. Web URL.
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    self.importWebURL(url)
                    NSLog("Shelfish: added URL item: %@", url.absoluteString)
                }
            }
            return true
        }
        // 3. Plain text (incl. RTF — handled separately below).
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
           !provider.hasItemConformingToTypeIdentifier(UTType.rtf.identifier) {
            _ = provider.loadObject(ofClass: NSString.self) { obj, _ in
                guard let s = obj as? String else { return }
                Task { @MainActor in
                    self.importStringSnippet(s)
                    NSLog("Shelfish: added text item: %@", String(s.prefix(40)))
                }
            }
            return true
        }
        // 4. Anything else that conforms to .data — try the most specific type
        //    first so the imported file gets the right extension (PDFs from Preview,
        //    images from web pages, etc. that don't always advertise .fileURL).
        if let bestType = bestDataType(for: provider) {
            loadAsFile(provider: provider, identifier: bestType.identifier)
            return true
        }
        return false
    }

    /// Pick the best UTType from a provider's registered types for use as a file:
    /// prefer the most specific, non-trivial concrete type.
    private func bestDataType(for provider: NSItemProvider) -> UTType? {
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        // Filter to "real file" types — exclude pure URL/text representations.
        let candidates = types.filter { type in
            type.conforms(to: .data) &&
            !type.conforms(to: .url) &&
            !type.conforms(to: .plainText)
        }
        // Heuristic: prefer the most specific. UTType doesn't have a great
        // "specificity" score, but anything that's not the abstract `.data`
        // or `.item` is preferable.
        if let specific = candidates.first(where: { $0 != .data && $0 != .item && $0 != .content }) {
            return specific
        }
        return candidates.first
    }

    /// Load a provider's content as a file. Tries `loadFileRepresentation` first
    /// (faster, preserves filename); falls back to `loadDataRepresentation` (works
    /// when the source app doesn't have a file rep registered).
    private func loadAsFile(provider: NSItemProvider, identifier: String) {
        let suggestedName = provider.suggestedName ?? "Item-\(Self.timestampSlug())"

        provider.loadFileRepresentation(forTypeIdentifier: identifier) { tempURL, fileError in
            if let tempURL {
                NSLog("Shelfish: file rep ok for %@, copying %@", identifier, tempURL.path)
                self.materializeFromTempURL(tempURL)
                return
            }
            if let fileError {
                NSLog("Shelfish: loadFileRepresentation(%@) failed: %@", identifier, "\(fileError)")
            }
            // Fall back to raw bytes.
            provider.loadDataRepresentation(forTypeIdentifier: identifier) { data, dataError in
                if let data {
                    NSLog("Shelfish: data rep ok for %@, %d bytes", identifier, data.count)
                    self.materializeFromData(data, suggestedName: suggestedName, identifier: identifier)
                    return
                }
                if let dataError {
                    NSLog("Shelfish: loadDataRepresentation(%@) failed: %@", identifier, "\(dataError)")
                }
            }
        }
    }

    /// Copy a temporary-URL file into our managed Temp/ and create the StashedItem.
    private func materializeFromTempURL(_ tempURL: URL) {
        do {
            let destination = try ShelfFiles.copyIntoManaged(source: tempURL)
            let utiString = (try? tempURL.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.identifier
            let isFolder = (try? tempURL.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            let isImage = UTType(utiString ?? "")?.conforms(to: .image) == true
            let kind: StashedItemKind = isFolder ? .folder : (isImage ? .image : .file)
            let displayName = tempURL.lastPathComponent

            Task { @MainActor in
                let item = StashedItem(
                    kind: kind,
                    displayName: displayName,
                    originalPath: tempURL.path,
                    managedPath: destination.path,
                    uti: utiString
                )
                self.viewModel.add(item)
                NSLog("Shelfish: added file item: %@", displayName)
            }
        } catch {
            NSLog("Shelfish: materialize copy failed: %@", "\(error)")
        }
    }

    /// Write raw data bytes to Temp/ with the right extension and create a StashedItem.
    private func materializeFromData(_ data: Data, suggestedName: String, identifier: String) {
        let type = UTType(identifier)
        let ext = type?.preferredFilenameExtension ?? "data"
        let baseName: String = {
            if suggestedName.contains(".") { return suggestedName }
            return "\(suggestedName).\(ext)"
        }()

        ShelfFiles.bootstrap()
        let dest = ShelfFiles.tempDirectory.appendingPathComponent(baseName)
        let unique = Self.uniqueDestination(dest)
        do {
            try data.write(to: unique, options: .atomic)
            let isImage = type?.conforms(to: .image) == true
            let kind: StashedItemKind = isImage ? .image : .file

            Task { @MainActor in
                let item = StashedItem(
                    kind: kind,
                    displayName: unique.lastPathComponent,
                    managedPath: unique.path,
                    uti: identifier
                )
                self.viewModel.add(item)
                NSLog("Shelfish: added file from data: %@", unique.lastPathComponent)
            }
        } catch {
            NSLog("Shelfish: materialize-from-data write failed: %@", "\(error)")
        }
    }

    // MARK: - Type-specific import

    @discardableResult
    private func importFile(at url: URL) -> Bool {
        // Some pasteboard URLs are security-scoped (rare for non-sandboxed apps,
        // but harmless to bracket).
        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer { if didStartAccess { url.stopAccessingSecurityScopedResource() } }

        let utiString = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.identifier
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        let isImage = UTType(utiString ?? "")?.conforms(to: .image) == true
        let kind: StashedItemKind = isFolder ? .folder : (isImage ? .image : .file)
        let displayName = url.lastPathComponent

        // Fallback chain: copyItem → Data read+write → in-place reference.
        // We never throw the drop away; worst case we record a path-only item
        // so the user can still drag it back out.
        let managed: URL? = {
            do {
                return try ShelfFiles.copyIntoManaged(source: url)
            } catch {
                NSLog("Shelfish: copyItem failed for %@: %@", url.path, "\(error)")
            }
            // Folders can't be Data() read; skip the second attempt for them.
            if !isFolder {
                do {
                    let data = try Data(contentsOf: url)
                    ShelfFiles.bootstrap()
                    let dest = ShelfFiles.tempDirectory.appendingPathComponent(displayName)
                    let unique = Self.uniqueDestination(dest)
                    try data.write(to: unique, options: .atomic)
                    return unique
                } catch {
                    NSLog("Shelfish: data fallback failed for %@: %@", url.path, "\(error)")
                }
            }
            return nil
        }()

        let item = StashedItem(
            kind: kind,
            displayName: displayName,
            originalPath: url.path,
            managedPath: managed?.path,
            uti: utiString
        )
        viewModel.add(item)
        return true
    }

    /// Append " 2", " 3", etc. to the basename until the path doesn't exist.
    private static func uniqueDestination(_ url: URL) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { return url }
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        let dir = url.deletingLastPathComponent()
        var counter = 2
        while true {
            let candidate = ext.isEmpty
                ? dir.appendingPathComponent("\(stem) \(counter)")
                : dir.appendingPathComponent("\(stem) \(counter).\(ext)")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            counter += 1
        }
    }

    @discardableResult
    private func importWebURL(_ url: URL) -> Bool {
        let item = StashedItem(
            kind: .url,
            displayName: url.host ?? url.absoluteString,
            textContent: url.absoluteString
        )
        viewModel.add(item)
        return true
    }

    private func importStringSnippet(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return }

        // Hex color sniff: #RGB, #RRGGBB, or #RRGGBBAA (or without leading #).
        if let hex = Self.normalizedHexColor(trimmed) {
            let item = StashedItem(
                kind: .color,
                displayName: hex,
                textContent: hex
            )
            viewModel.add(item)
            return
        }

        // URL sniff for bare web URLs that came across as text.
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           ["http", "https", "ftp", "mailto"].contains(scheme) {
            _ = importWebURL(url)
            return
        }

        let summary = String(trimmed.prefix(60))
        let item = StashedItem(
            kind: .text,
            displayName: summary,
            textContent: trimmed
        )
        viewModel.add(item)
    }

    @discardableResult
    private func importImageData(_ data: Data, fileExtension ext: String) -> Bool {
        let name = "Pasted-\(Self.timestampSlug()).\(ext)"
        let url = ShelfFiles.tempDirectory.appendingPathComponent(name)
        ShelfFiles.bootstrap()
        do {
            try data.write(to: url, options: .atomic)
            let item = StashedItem(
                kind: .image,
                displayName: name,
                managedPath: url.path,
                uti: ext == "png" ? UTType.png.identifier : UTType.tiff.identifier
            )
            viewModel.add(item)
            return true
        } catch {
            return false
        }
    }

    private func importColor(_ color: NSColor) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        let r = Int(round(rgb.redComponent * 255))
        let g = Int(round(rgb.greenComponent * 255))
        let b = Int(round(rgb.blueComponent * 255))
        let hex = String(format: "#%02X%02X%02X", r, g, b)
        let item = StashedItem(kind: .color, displayName: hex, textContent: hex)
        viewModel.add(item)
    }

    // MARK: - Helpers

    /// Returns a normalized "#RRGGBB" or "#RRGGBBAA" string if the input looks like a hex color.
    static func normalizedHexColor(_ s: String) -> String? {
        var raw = s
        if raw.hasPrefix("#") { raw.removeFirst() }
        let allowed = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        guard raw.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        switch raw.count {
        case 3:
            let chars = Array(raw)
            let expanded = "\(chars[0])\(chars[0])\(chars[1])\(chars[1])\(chars[2])\(chars[2])"
            return "#" + expanded.uppercased()
        case 6, 8:
            return "#" + raw.uppercased()
        default:
            return nil
        }
    }

    private static func timestampSlug() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: Date())
    }
}

// MARK: - NSColor pasteboard helper

private extension NSColor {
    convenience init?(from pasteboard: NSPasteboard) {
        // NSColor has its own pasteboard reading via NSPasteboardReading,
        // but the read* APIs work fine for the common cases we'll see.
        guard let read = pasteboard.readObjects(forClasses: [NSColor.self]) as? [NSColor],
              let first = read.first else {
            return nil
        }
        // Initialize self to a safe zero, then copy components from `first`.
        // (NSColor doesn't expose a copy initializer on all subclasses, so we go via sRGB.)
        guard let rgb = first.usingColorSpace(.sRGB) else { return nil }
        self.init(srgbRed: rgb.redComponent,
                  green: rgb.greenComponent,
                  blue: rgb.blueComponent,
                  alpha: rgb.alphaComponent)
    }
}
