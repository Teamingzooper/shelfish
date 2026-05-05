import AppKit
import UniformTypeIdentifiers

/// The custom NSView that lives inside the NSStatusItem.
/// Its job is single-purpose: detect when a drag-hover starts over the
/// menu-bar icon and notify the controller so the popover can pop up
/// *before* the user releases the mouse — that's the whole product idea.
@MainActor
final class DragSensitiveStatusView: NSView {

    var onClick: (() -> Void)?
    var onDragEntered: (() -> Void)?
    var onDrop: ((NSPasteboard) -> Void)?

    private let icon: NSImage = {
        let img = CrabIcon.makeTemplateImage(size: NSSize(width: 18, height: 18))
        // Drawn explicitly white inside CrabIcon — leave isTemplate alone.
        return img
    }()

    private var isHighlighted = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        // Every type the spec calls out: files, folders, plain & rich text,
        // URLs, hex codes (delivered as text), and colors from design tools.
        let types: [NSPasteboard.PasteboardType] = [
            .fileURL,
            .URL,
            .string,
            .rtf,
            .html,
            .png,
            .tiff,
            .color,
            NSPasteboard.PasteboardType(UTType.image.identifier),
            NSPasteboard.PasteboardType(UTType.folder.identifier),
            NSPasteboard.PasteboardType(UTType.item.identifier)
        ]
        registerForDraggedTypes(types)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var allowsVibrancy: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted {
            // Match the standard menu-bar selection background.
            NSColor.selectedContentBackgroundColor.withAlphaComponent(0.85).setFill()
            dirtyRect.fill()
        }
        let imageSize = icon.size
        let x = (bounds.width - imageSize.width) / 2
        let y = (bounds.height - imageSize.height) / 2
        icon.draw(in: NSRect(x: x, y: y, width: imageSize.width, height: imageSize.height))
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        isHighlighted = true
        onClick?()
        // The popover toggle handles its own dismissal; we just flash highlight.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.isHighlighted = false
        }
    }

    // MARK: - NSDraggingDestination

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        isHighlighted = true
        onDragEntered?()
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        // We deliberately do NOT close the popover here — the user is
        // most likely moving the cursor down into the popover to drop.
        isHighlighted = false
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        return true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        // Always return true so the file does NOT animate back to its origin
        // — even if the copy itself fails, the importer falls back to an
        // in-place reference rather than rejecting the drop.
        onDrop?(sender.draggingPasteboard)
        return true
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        isHighlighted = false
    }
}
