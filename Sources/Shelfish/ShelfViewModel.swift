import Foundation
import SwiftData
import Observation

/// Coordinates all writes to the SwiftData store and to the on-disk Temp/ folder.
/// Reads stay in SwiftUI views via `@Query` so the popover refreshes automatically.
@MainActor
@Observable
final class ShelfViewModel {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func add(_ item: StashedItem) {
        // Auto-assign a position so new items always land on top.
        item.position = (highestPosition() ?? -1) + 1
        context.insert(item)
        try? context.save()
    }

    private func highestPosition() -> Int? {
        var fd = FetchDescriptor<StashedItem>(
            sortBy: [SortDescriptor(\.position, order: .reverse)]
        )
        fd.fetchLimit = 1
        return (try? context.fetch(fd))?.first?.position
    }

    /// Move `sourceID` so it sits in the slot currently occupied by `targetID`.
    /// All affected items get renumbered top-down (n-1, n-2, …, 0).
    func reorder(sourceID: UUID, beforeTargetID targetID: UUID) {
        guard sourceID != targetID else { return }
        do {
            var ordered = try context.fetch(
                FetchDescriptor<StashedItem>(
                    sortBy: [SortDescriptor(\.position, order: .reverse)]
                )
            )
            guard let sourceIdx = ordered.firstIndex(where: { $0.id == sourceID }),
                  let targetIdx = ordered.firstIndex(where: { $0.id == targetID }) else {
                return
            }
            let item = ordered.remove(at: sourceIdx)
            // After removal indices may shift; if source was BEFORE target, the
            // target's new index is one less.
            let insertIdx = sourceIdx < targetIdx ? targetIdx - 1 : targetIdx
            ordered.insert(item, at: insertIdx)
            // Renumber: top of grid = highest position.
            for (i, it) in ordered.enumerated() {
                it.position = ordered.count - 1 - i
            }
            try context.save()
        } catch {
            NSLog("Shelfish: reorder failed: %@", "\(error)")
        }
    }

    func togglePin(_ item: StashedItem) {
        item.isPinned.toggle()
        try? context.save()
    }

    func remove(_ item: StashedItem) {
        if let path = item.managedPath {
            ShelfFiles.deleteManagedFile(at: URL(fileURLWithPath: path))
        }
        context.delete(item)
        try? context.save()
    }

    func clearAll() {
        do {
            let all = try context.fetch(FetchDescriptor<StashedItem>())
            for item in all {
                if let path = item.managedPath {
                    ShelfFiles.deleteManagedFile(at: URL(fileURLWithPath: path))
                }
                context.delete(item)
            }
            try context.save()
        } catch {
            NSLog("Shelfish: clearAll failed: %@", "\(error)")
        }
    }

    /// Clears everything except pinned items. Used by the "Until I quit" shelf life.
    func clearUnpinned() {
        do {
            let predicate = #Predicate<StashedItem> { !$0.isPinned }
            let unpinned = try context.fetch(FetchDescriptor(predicate: predicate))
            for item in unpinned {
                if let path = item.managedPath {
                    ShelfFiles.deleteManagedFile(at: URL(fileURLWithPath: path))
                }
                context.delete(item)
            }
            try context.save()
        } catch {
            NSLog("Shelfish: clearUnpinned failed: %@", "\(error)")
        }
    }

    /// Used by ShelfLifeManager. Deletes anything stashed before `cutoff`,
    /// **except** items the user pinned.
    func purgeOlderThan(_ cutoff: Date) {
        do {
            let predicate = #Predicate<StashedItem> {
                $0.dateAdded < cutoff && !$0.isPinned
            }
            let expired = try context.fetch(FetchDescriptor(predicate: predicate))
            for item in expired {
                if let path = item.managedPath {
                    ShelfFiles.deleteManagedFile(at: URL(fileURLWithPath: path))
                }
                context.delete(item)
            }
            try context.save()
        } catch {
            NSLog("Shelfish: purge failed: %@", "\(error)")
        }
    }
}
