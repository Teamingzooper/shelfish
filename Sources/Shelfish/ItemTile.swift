import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// A single grid cell. Renders the right thumbnail for each kind, supports
/// click-to-select, hover-to-reveal-delete, drag-out, context menu, and Quick Look.
struct ItemTile: View {
    let item: StashedItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void
    let onQuickLook: () -> Void
    let onTogglePin: () -> Void
    /// Called when the user starts dragging this tile. Used by the parent to
    /// suppress the .onDrop handler when a self-drag is dropped back onto the
    /// popover (which would otherwise create a duplicate item).
    let onDragStarted: () -> Void
    /// Called when something is dropped on THIS tile. Returns `true` if the
    /// parent treated the drop as a reorder; `false` falls through to the
    /// outer drop target.
    let onReorderTarget: (UUID) -> Bool

    @State private var isHovered: Bool = false
    @State private var isReorderTarget: Bool = false

    private let tileSize: CGFloat = 84
    private let cornerRadius: CGFloat = 12

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.thinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .strokeBorder(.white.opacity(0.06), lineWidth: 0.5)
                    }
                thumbnail
                    .frame(width: tileSize - 14, height: tileSize - 14)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius - 4))
            }
            .frame(width: tileSize, height: tileSize)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(borderStyle, lineWidth: borderWidth)
            }
            .overlay(alignment: .topLeading) {
                if item.isPinned {
                    PinBadge()
                        .padding(4)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    Button(action: onDelete) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(0.65), .regularMaterial)
                            .symbolRenderingMode(.palette)
                            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                    .padding(4)
                    .help("Remove from shelf")
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .scaleEffect(isHovered ? 1.05 : 1.0)
            .shadow(
                color: .black.opacity(isHovered ? 0.18 : 0),
                radius: isHovered ? 8 : 0,
                y: isHovered ? 3 : 0
            )

            Text(item.displayName)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: tileSize)
                .foregroundStyle(.primary)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onQuickLook() }
        .onTapGesture { onSelect() }
        .onHover { hovering in
            withAnimation(.spring(response: 0.32, dampingFraction: 0.65)) {
                isHovered = hovering
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.65), value: isSelected)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isReorderTarget)
        .animation(.spring(response: 0.4, dampingFraction: 0.65), value: item.isPinned)
        .modifier(DragOut(item: item, tileSize: tileSize, onDragStarted: onDragStarted))
        .onDrop(of: [.item, .fileURL, .url, .text], isTargeted: $isReorderTarget) { _, _ in
            // Only accept the drop if the parent treats it as a reorder
            // (i.e. it knows about an active internal drag). External drops
            // fall through to ShelfView's outer .onDrop.
            return onReorderTarget(item.id)
        }
        .contextMenu { contextMenu }
    }

    // MARK: - Borders

    private var borderStyle: AnyShapeStyle {
        if isReorderTarget {
            return AnyShapeStyle(LinearGradient(
                colors: [Color.accentColor, Color.accentColor.opacity(0.6)],
                startPoint: .top,
                endPoint: .bottom
            ))
        }
        if isSelected {
            return AnyShapeStyle(LinearGradient(
                colors: [Color.accentColor, Color.accentColor.opacity(0.7)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
        }
        return AnyShapeStyle(Color.clear)
    }

    private var borderWidth: CGFloat {
        isReorderTarget ? 3 : (isSelected ? 2.5 : 0)
    }

    @ViewBuilder
    private var thumbnail: some View {
        switch item.kind {
        case .file:
            FileIconView(path: item.managedPath ?? item.originalPath)
        case .folder:
            Image(systemName: "folder.fill")
                .resizable().scaledToFit()
                .foregroundStyle(.tint)
                .padding(8)
        case .image:
            ImageThumbnail(path: item.managedPath)
        case .text:
            TextSnippetView(text: item.textContent ?? item.displayName)
        case .url:
            URLBadgeView(urlString: item.textContent ?? "")
        case .color:
            ColorSwatchView(hex: item.textContent ?? item.displayName)
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button(item.isPinned ? "Unpin" : "Pin") { onTogglePin() }

        Divider()

        Button("Quick Look") { onQuickLook() }
            .disabled(item.managedURL == nil)

        if let path = item.managedPath {
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
            Button("Open") {
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
        }

        if item.kind == .url, let s = item.textContent, let url = URL(string: s) {
            Button("Open URL") {
                NSWorkspace.shared.open(url)
            }
        }

        if let text = item.textContent {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }

        Divider()

        Button("Delete", role: .destructive) { onDelete() }
    }
}

// MARK: - Drag-out modifier

/// We use `.onDrag` (returning an `NSItemProvider`) instead of `.draggable`
/// because SwiftUI's `.draggable(URL)` does not always translate into a proper
/// public.file-url drag for AppKit apps like Finder. NSItemProvider gives us
/// full control over the advertised type identifiers.
private struct DragOut: ViewModifier {
    let item: StashedItem
    let tileSize: CGFloat
    let onDragStarted: () -> Void

    func body(content: Content) -> some View {
        content.onDrag(
            {
                onDragStarted()
                return NSItemProvider.shelfishProvider(for: item)
            },
            preview: { DragPreview(label: item.displayName, tileSize: tileSize) }
        )
    }
}

/// Internal-only UTI we tag every outgoing drag with, so the popover's own
/// `.onDrop` handler can recognize and ignore drops of items that came from
/// the shelf itself (the user dragged a tile around inside the popover and let
/// go — without that filter, we'd happily import a duplicate).
let shelfishInternalDragType = "com.shelfish.internal.drag"

private extension NSItemProvider {
    static func shelfishProvider(for item: StashedItem) -> NSItemProvider {
        let provider: NSItemProvider
        switch item.kind {
        case .file, .folder, .image:
            if let url = item.managedURL, FileManager.default.fileExists(atPath: url.path) {
                let p = NSItemProvider()
                p.suggestedName = url.lastPathComponent

                // 1. NSURL object — advertises `public.file-url` and `public.url`.
                //    This is what Electron/Chromium apps (Claude, WhatsApp, Slack,
                //    Discord, browser windows) read out of the drop's dataTransfer.files.
                p.registerObject(url as NSURL, visibility: .all)

                // 2. File representation under the file's actual UTI (e.g.
                //    com.adobe.pdf, public.png) — what Finder, Mail, Photoshop,
                //    Pages, and other native macOS targets ask for.
                let uti = (try? url.resourceValues(forKeys: [.contentTypeKey]))?
                    .contentType?.identifier
                if let uti, uti != UTType.data.identifier {
                    p.registerFileRepresentation(
                        forTypeIdentifier: uti,
                        fileOptions: [],
                        visibility: .all
                    ) { completion in
                        completion(url, true, nil)
                        return nil
                    }
                }

                // 3. File representation under `public.data` — generic catch-all.
                p.registerFileRepresentation(
                    forTypeIdentifier: UTType.data.identifier,
                    fileOptions: [],
                    visibility: .all
                ) { completion in
                    completion(url, true, nil)
                    return nil
                }

                provider = p
            } else {
                provider = NSItemProvider()
            }
        case .url:
            if let s = item.textContent, let url = URL(string: s) {
                provider = NSItemProvider(object: url as NSURL)
            } else {
                provider = NSItemProvider(object: (item.textContent ?? item.displayName) as NSString)
            }
        case .text, .color:
            provider = NSItemProvider(object: (item.textContent ?? item.displayName) as NSString)
        }

        // Tag this provider as ours, with `.ownProcess` visibility so the marker
        // is invisible to other apps. When the drop comes back to us, we'll
        // see the marker and skip the duplicate import.
        provider.registerDataRepresentation(
            forTypeIdentifier: shelfishInternalDragType,
            visibility: .ownProcess
        ) { completion in
            completion(Data([0x01]), nil)
            return nil
        }

        NSLog("Shelfish: drag-out provider for '%@' (kind=%@) types: %@",
              item.displayName,
              "\(item.kind)",
              provider.registeredTypeIdentifiers.joined(separator: ", "))
        return provider
    }
}

private struct DragPreview: View {
    let label: String
    let tileSize: CGFloat

    var body: some View {
        VStack {
            Image(systemName: "doc")
                .font(.system(size: 24))
            Text(label).font(.system(size: 9)).lineLimit(1)
        }
        .frame(width: tileSize, height: tileSize)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Per-kind thumbnail subviews

private struct FileIconView: View {
    let path: String?

    var body: some View {
        if let path, FileManager.default.fileExists(atPath: path) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "doc")
                .resizable().scaledToFit()
                .foregroundStyle(.secondary)
                .padding(8)
        }
    }
}

private struct ImageThumbnail: View {
    let path: String?

    var body: some View {
        if let path, let nsImage = NSImage(contentsOfFile: path) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFill()
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            Image(systemName: "photo")
                .resizable().scaledToFit()
                .foregroundStyle(.secondary)
                .padding(8)
        }
    }
}

private struct TextSnippetView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text)
                .font(.system(size: 9, design: .default))
                .lineLimit(6)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(4)
        }
        .background(Color(NSColor.textBackgroundColor).opacity(0.6),
                    in: RoundedRectangle(cornerRadius: 4))
    }
}

private struct URLBadgeView: View {
    let urlString: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "link")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.tint)
            Text(URL(string: urlString)?.host ?? urlString)
                .font(.system(size: 9))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
        }
        .padding(4)
    }
}

private struct ColorSwatchView: View {
    let hex: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(swatchColor)
            Text(hex.uppercased())
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(textColor)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(.regularMaterial, in: Capsule())
        }
    }

    private var swatchColor: Color {
        Color(nsColor: NSColor.fromHex(hex) ?? NSColor.systemGray)
    }

    private var textColor: Color { .primary }
}

// MARK: - Pin badge

private struct PinBadge: View {
    var body: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(4)
            .background(
                Circle().fill(Color.accentColor)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
            )
            .rotationEffect(.degrees(-25))
    }
}

// MARK: - Hex parsing helper

private extension NSColor {
    static func fromHex(_ s: String) -> NSColor? {
        var raw = s
        if raw.hasPrefix("#") { raw.removeFirst() }
        switch raw.count {
        case 6:
            guard let v = UInt32(raw, radix: 16) else { return nil }
            return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255,
                           green:    CGFloat((v >> 8)  & 0xff) / 255,
                           blue:     CGFloat( v        & 0xff) / 255,
                           alpha: 1)
        case 8:
            guard let v = UInt32(raw, radix: 16) else { return nil }
            return NSColor(srgbRed: CGFloat((v >> 24) & 0xff) / 255,
                           green:    CGFloat((v >> 16) & 0xff) / 255,
                           blue:     CGFloat((v >> 8)  & 0xff) / 255,
                           alpha:    CGFloat( v        & 0xff) / 255)
        default:
            return nil
        }
    }
}
