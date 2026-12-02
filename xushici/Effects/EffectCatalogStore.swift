//
//  EffectCatalogStore.swift
//  xushici
//

import Foundation
import Observation

/// Soft-delete → recycle bin; permanent delete hides from UI forever (code stays).
@Observable
@MainActor
final class EffectCatalogStore {
    private(set) var trashedIDs: Set<String> = []
    private(set) var permanentlyDeletedIDs: Set<String> = []

    private let fileURL: URL
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
    private let decoder = JSONDecoder()

    init(fileName: String = "effect_catalog_removed.json") {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        fileURL = docs.appendingPathComponent(fileName)
        load()
    }

    var visibleEffects: [EffectID] {
        EffectID.allCases.filter { id in
            let key = id.rawValue
            return !trashedIDs.contains(key) && !permanentlyDeletedIDs.contains(key)
        }
    }

    var trashedEffects: [EffectID] {
        EffectID.allCases.filter { trashedIDs.contains($0.rawValue) }
    }

    var hasTrashedEffects: Bool { !trashedIDs.isEmpty }

    /// Move to recycle bin (soft delete).
    func moveToTrash(_ id: EffectID) {
        let key = id.rawValue
        guard !permanentlyDeletedIDs.contains(key) else { return }
        trashedIDs.insert(key)
        save()
    }

    func moveToTrash(at offsets: IndexSet, from visible: [EffectID]) {
        for index in offsets {
            guard visible.indices.contains(index) else { continue }
            let key = visible[index].rawValue
            guard !permanentlyDeletedIDs.contains(key) else { continue }
            trashedIDs.insert(key)
        }
        save()
    }

    func restoreFromTrash(_ id: EffectID) {
        trashedIDs.remove(id.rawValue)
        save()
    }

    func restoreAllFromTrash() {
        trashedIDs.removeAll()
        save()
    }

    /// Remove from recycle bin permanently (still only UI-level; EffectID remains in code).
    func permanentlyDelete(_ id: EffectID) {
        let key = id.rawValue
        trashedIDs.remove(key)
        permanentlyDeletedIDs.insert(key)
        save()
    }

    func permanentlyDelete(at offsets: IndexSet, from trashed: [EffectID]) {
        for index in offsets {
            guard trashed.indices.contains(index) else { continue }
            let key = trashed[index].rawValue
            trashedIDs.remove(key)
            permanentlyDeletedIDs.insert(key)
        }
        save()
    }

    func emptyTrash() {
        for key in trashedIDs {
            permanentlyDeletedIDs.insert(key)
        }
        trashedIDs.removeAll()
        save()
    }

    // MARK: - Persistence

    private struct Snapshot: Codable {
        var trashedIDs: [String]
        var permanentlyDeletedIDs: [String]
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            trashedIDs = []
            permanentlyDeletedIDs = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            if let snapshot = try? decoder.decode(Snapshot.self, from: data) {
                trashedIDs = Set(snapshot.trashedIDs)
                permanentlyDeletedIDs = Set(snapshot.permanentlyDeletedIDs)
                // Belts: never show the same id in both buckets.
                trashedIDs.subtract(permanentlyDeletedIDs)
            } else {
                // Migrate legacy `[String]` soft-delete list → trash.
                let legacy = try decoder.decode([String].self, from: data)
                trashedIDs = Set(legacy)
                permanentlyDeletedIDs = []
                save()
            }
        } catch {
            print("EffectCatalogStore load failed: \(error)")
            trashedIDs = []
            permanentlyDeletedIDs = []
        }
    }

    private func save() {
        do {
            let snapshot = Snapshot(
                trashedIDs: trashedIDs.sorted(),
                permanentlyDeletedIDs: permanentlyDeletedIDs.sorted()
            )
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            print("EffectCatalogStore save failed: \(error)")
        }
    }
}
