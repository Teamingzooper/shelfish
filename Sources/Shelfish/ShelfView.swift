import SwiftUI
import SwiftData
import QuickLook
import UniformTypeIdentifiers

/// The popover's content. Modern Sequoia-styled grid + drop target + empty state.
struct ShelfView: View {
    let viewModel: ShelfViewModel
    /// Passed in (rather than constructed inline) so it's a single, long-lived
    /// instance owned by the StatusBarController. A fresh-per-render importer
    /// would be deallocated before its async loadFileRepresentation closures
    /// fire, silently dropping every import.
    let importer: ItemImporter

    @Query(
        sort: [
            SortDescriptor(\StashedItem.position, order: .reverse),
            SortDescriptor(\StashedItem.dateAdded, order: .reverse)
        ]
    ) private var items: [StashedItem]
    @Environment(\.openSettings) private var openSettings

    @State private var selectedID: UUID?
    @State private var quickLookURL: URL?
    @State private var isDropTargeted: Bool = false
    @State private var dropPulse: CGFloat = 1.0
    /// First-launch onboarding flag. Set to true once the user dismisses the
    /// onboarding card, OR auto-graduates the moment they add their first item.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding: Bool = false
    /// Set when an ItemTile starts a drag-out from inside the popover. Checked
    /// in `.onDrop` so we don't import a duplicate when the user drags a tile
    /// around and releases over the same shelf.
    @State private var isInternalDragActive: Bool = false
    /// The ID of the item currently being dragged from within the shelf — used
    /// to power tile-vs-tile reordering.
    @State private var dragSourceID: UUID?

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 120), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            header
            content
            footer
        }
        .frame(width: 360, height: 480)
        .background(.ultraThinMaterial)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.4))
        .onDrop(of: Self.acceptedTypes, isTargeted: $isDropTargeted) { providers in
            // If a tile started a drag inside the popover and the user released
            // over the same shelf (or anywhere — we can't distinguish), skip
            // the import. Otherwise we'd happily duplicate the item.
            if isInternalDragActive {
                isInternalDragActive = false
                return false
            }
            return importer.importItems(providers: providers)
        }
        .overlay { dropOverlay }
        .quickLookPreview($quickLookURL)
        .onReceive(NotificationCenter.default.publisher(for: .shelfishQuickLookKey)) { _ in
            _ = triggerQuickLook()
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: items.count)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDropTargeted)
        .onChange(of: items.count) { _, new in
            // First successful stash auto-graduates the user past onboarding.
            if new > 0 && !hasSeenOnboarding {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                    hasSeenOnboarding = true
                }
            }
        }
        .onChange(of: isDropTargeted) { _, targeted in
            if targeted {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                    dropPulse = 1.04
                }
            } else {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                    dropPulse = 1.0
                }
            }
        }
    }

    // MARK: Subviews

    private var header: some View {
        HStack(spacing: 10) {
            Text("Shelfish")
                .font(.system(size: 15, weight: .semibold, design: .rounded))

            if !items.isEmpty {
                Text("\(items.count)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                    .transition(.scale.combined(with: .opacity))
            }

            Spacer()

            Menu {
                Button("Clear All", role: .destructive) {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                        viewModel.clearAll()
                    }
                }
                .disabled(items.isEmpty)

                Divider()

                Button("Settings…") {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }

                Button("Quit Shelfish") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(.quaternary.opacity(0.5), in: Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 26)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var content: some View {
        if items.isEmpty && !hasSeenOnboarding {
            OnboardingView(onDismiss: {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                    hasSeenOnboarding = true
                }
            })
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else if items.isEmpty {
            EmptyShelfView()
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(items) { item in
                        ItemTile(
                            item: item,
                            isSelected: item.id == selectedID,
                            onSelect: {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                                    selectedID = item.id
                                }
                            },
                            onDelete: {
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                                    viewModel.remove(item)
                                }
                            },
                            onQuickLook: { triggerQuickLook(for: item) },
                            onTogglePin: {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) {
                                    viewModel.togglePin(item)
                                }
                            },
                            onDragStarted: {
                                isInternalDragActive = true
                                dragSourceID = item.id
                                // Safety reset: drags that go to other apps
                                // never trigger our .onDrop, so the flag would
                                // get stuck. 10s is well past any realistic drag.
                                DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                                    isInternalDragActive = false
                                    dragSourceID = nil
                                }
                            },
                            onReorderTarget: { targetID in
                                guard let sourceID = dragSourceID, sourceID != targetID else {
                                    return false
                                }
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                                    viewModel.reorder(sourceID: sourceID, beforeTargetID: targetID)
                                }
                                isInternalDragActive = false
                                dragSourceID = nil
                                return true
                            }
                        )
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.4).combined(with: .opacity)
                                .animation(.spring(response: 0.45, dampingFraction: 0.6)),
                            removal: .scale(scale: 0.6).combined(with: .opacity)
                                .animation(.spring(response: 0.3, dampingFraction: 0.7))
                        ))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("Drop files, text, URLs, or colors")
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer()
            if let id = selectedID, items.contains(where: { $0.id == id }) {
                Text("Space ⏎ Quick Look")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder
    private var dropOverlay: some View {
        if isDropTargeted {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.accentColor, Color.accentColor.opacity(0.6)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2.5
                )
                .padding(6)
                .scaleEffect(dropPulse)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    // MARK: Quick Look

    private func triggerQuickLook() -> KeyPress.Result {
        guard let id = selectedID,
              let item = items.first(where: { $0.id == id }) else {
            return .ignored
        }
        triggerQuickLook(for: item)
        return .handled
    }

    private func triggerQuickLook(for item: StashedItem) {
        if let url = item.managedURL {
            quickLookURL = url
        }
    }

    // MARK: Drop types

    static let acceptedTypes: [UTType] = [
        .fileURL,
        .url,
        .image,
        .pdf,
        .plainText,
        .rtf,
        .png,
        .tiff,
        .jpeg,
        .data,
        .text,
        .item
    ]
}

private struct EmptyShelfView: View {
    @State private var float: CGFloat = 0

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "tray")
                .font(.system(size: 56, weight: .ultraLight))
                .foregroundStyle(.tertiary)
                .offset(y: float)
                .onAppear {
                    withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                        float = -6
                    }
                }
            VStack(spacing: 6) {
                Text("Your shelf is empty")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text("Drag a file, snippet, URL, or color\nfrom anywhere onto the menu-bar icon.")
                    .font(.system(size: 12, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.tertiary)
                    .lineSpacing(2)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
