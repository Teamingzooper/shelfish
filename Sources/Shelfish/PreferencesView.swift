import SwiftUI
import SwiftData

struct PreferencesView: View {
    @AppStorage(ShelfLifeManager.userDefaultsKey) private var lifeRaw: String =
        ShelfLife.twentyFourHours.rawValue

    @Environment(\.modelContext) private var context
    @Query private var allItems: [StashedItem]

    var body: some View {
        Form {
            Section("Shelf Life") {
                Picker("Auto-cleanup", selection: $lifeRaw) {
                    ForEach(ShelfLife.allCases) { life in
                        Text(life.label).tag(life.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Text("Items older than the chosen window are removed automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Storage") {
                LabeledContent("Items stashed", value: "\(allItems.count)")
                LabeledContent("Cache folder", value: ShelfFiles.tempDirectory.path)
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([ShelfFiles.tempDirectory])
                }
                Button("Empty Shelf", role: .destructive) {
                    let vm = ShelfViewModel(context: context)
                    vm.clearAll()
                }
                .disabled(allItems.isEmpty)
            }

            Section("Global Hotkey") {
                LabeledContent("Open shelf from anywhere", value: "⌘ ⌃ V")
                Text("Pressing the hotkey from outside Shelfish needs Accessibility permission. Grant it in System Settings → Privacy & Security → Accessibility, then re-launch Shelfish. The hotkey works inside Shelfish (Settings, etc.) without permission.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Accessibility Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }

            Section("About") {
                Text("Shelfish is a temporary holding zone for files, text, URLs, and colors you're juggling between apps. Pinned items survive auto-cleanup; drag tiles to reorder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 380)
    }
}
