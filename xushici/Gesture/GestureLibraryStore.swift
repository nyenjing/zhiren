//
//  GestureLibraryStore.swift
//  xushici
//

import Foundation
import Observation

@Observable
@MainActor
final class GestureLibraryStore {
    private(set) var gestures: [SavedGesture] = []

    private let fileURL: URL
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(fileName: String = "gesture_library.json") {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        fileURL = docs.appendingPathComponent(fileName)
        load()
    }

    func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            gestures = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            gestures = try decoder.decode([SavedGesture].self, from: data)
        } catch {
            print("GestureLibraryStore load failed: \(error)")
            gestures = []
        }
    }

    func save() {
        do {
            let data = try encoder.encode(gestures)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            print("GestureLibraryStore save failed: \(error)")
        }
    }

    @discardableResult
    func add(name: String, features: GestureFeatureVector) -> SavedGesture {
        let item = SavedGesture(
            name: name,
            isEnabledForRecognition: false,
            features: features
        )
        gestures.append(item)
        save()
        return item
    }

    func rename(id: UUID, to name: String) {
        guard let idx = gestures.firstIndex(where: { $0.id == id }) else { return }
        gestures[idx].name = name
        save()
    }

    func delete(id: UUID) {
        gestures.removeAll { $0.id == id }
        save()
    }

    func setEnabled(id: UUID, enabled: Bool) {
        guard let idx = gestures.firstIndex(where: { $0.id == id }) else { return }
        gestures[idx].isEnabledForRecognition = enabled
        save()
    }

    /// Export all recordings, preserving names, poses and recognition switches.
    func exportJSON() throws -> Data {
        try encoder.encode(gestures)
    }

    func nextDefaultName() -> String {
        "手势 \(gestures.count + 1)"
    }
}
