import Foundation
import Testing
@testable import xushici

struct GestureExportTests {
    @Test @MainActor func exportPreservesAllRecordingsAndRecognitionFlags() throws {
        let fileName = "export-test-\(UUID().uuidString).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = GestureLibraryStore(fileName: fileName)
        var pose = GestureFeatureVector()
        pose.leftIndex = 0.8
        pose.rightIndex = 0.4
        let first = store.add(name: "测试结印", features: pose)
        store.setEnabled(id: first.id, enabled: true)
        store.add(name: "尚未启用", features: pose)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let exported = try decoder.decode([SavedGesture].self, from: store.exportJSON())
        #expect(exported.count == 2)
        #expect(exported[0].id == first.id)
        #expect(exported[0].name == "测试结印")
        #expect(exported[0].features == pose)
        #expect(exported[0].isEnabledForRecognition)
        #expect(!exported[1].isEnabledForRecognition)
    }
}
