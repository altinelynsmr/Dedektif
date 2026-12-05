import Foundation
import Observation

/// Bitmiş vakaların arşivi. Cihazda bir dosyada ve iCloud'da tutulur; iki taraf kimliğe göre birleştirilir.
@MainActor
@Observable
final class ArchiveStore {
    nonisolated static let maxEntries = 500

    private(set) var entries: [ArchiveEntry] = []

    private let fileURL: URL?
    private let cloud: KeyValueSyncing

    /// `fileURL` nil ise yalnızca bellekte ve iCloud'da tutulur (testler için).
    init(fileURL: URL?, cloud: KeyValueSyncing) {
        self.fileURL = fileURL
        self.cloud = cloud
        let local = ArchiveStore.readFile(fileURL)
        let remote = ArchiveStore.decode(cloud.data(forKey: CloudKeys.archive))
        entries = ArchiveStore.merge(local, remote)
        if entries.count != local.count || entries.count != remote.count {
            persist()
        }
    }

    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Archive.json", isDirectory: false)
    }

    // MARK: - Okuma

    func entries(for caseID: String) -> [ArchiveEntry] {
        entries.filter { $0.caseID == caseID }
    }

    /// En az hamleyle çözülmüş kayıt.
    func bestSolved(for caseID: String) -> ArchiveEntry? {
        entries
            .filter { $0.caseID == caseID && $0.outcome == .solved }
            .min { $0.moves < $1.moves }
    }

    func hasFinished(_ caseID: String) -> Bool {
        entries.contains { $0.caseID == caseID }
    }

    var solvedCaseIDs: Set<String> {
        Set(entries.filter { $0.outcome == .solved }.map(\.caseID))
    }

    // MARK: - Yazma

    func add(_ entry: ArchiveEntry) {
        entries = ArchiveStore.merge(entries, [entry])
        persist()
    }

    /// Bütün arşivi cihazdan ve iCloud'dan siler.
    func removeAll() {
        entries = []
        cloud.set(nil, forKey: CloudKeys.archive)
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    /// iCloud'dan gelen değişikliği birleştirir.
    func reloadFromCloud() {
        let remote = ArchiveStore.decode(cloud.data(forKey: CloudKeys.archive))
        let merged = ArchiveStore.merge(entries, remote)
        guard merged != entries else { return }
        entries = merged
        persist()
    }

    // MARK: - İç işler

    private func persist() {
        guard let data = try? SyncCoding.encoder().encode(entries) else { return }
        cloud.set(data, forKey: CloudKeys.archive)
        if let fileURL {
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    private static func readFile(_ url: URL?) -> [ArchiveEntry] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        return decode(data)
    }

    private static func decode(_ data: Data?) -> [ArchiveEntry] {
        guard let data else { return [] }
        return (try? SyncCoding.decoder().decode([ArchiveEntry].self, from: data)) ?? []
    }

    /// Kimliğe göre birleşim; en yeni önce. Çok büyürse en eskiler atılır.
    nonisolated static func merge(_ a: [ArchiveEntry], _ b: [ArchiveEntry]) -> [ArchiveEntry] {
        var byID: [UUID: ArchiveEntry] = [:]
        for entry in a + b { byID[entry.id] = entry }
        let sorted = byID.values.sorted {
            $0.finishedAt == $1.finishedAt ? $0.id.uuidString < $1.id.uuidString : $0.finishedAt > $1.finishedAt
        }
        return Array(sorted.prefix(maxEntries))
    }
}
