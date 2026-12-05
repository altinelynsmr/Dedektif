import Foundation

/// iCloud anahtar-değer deposunun soyutlaması. Testlerde bellek içi sürüm kullanılır.
protocol KeyValueSyncing: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

/// NSUbiquitousKeyValueStore üzerinden iCloud eşitlemesi.
/// Uygulamada iCloud yetkisi (Key-value storage) yoksa sessizce yalnızca yerelde çalışır; çökmez.
final class UbiquitousKeyValueSync: KeyValueSyncing {
    private let store = NSUbiquitousKeyValueStore.default

    func data(forKey key: String) -> Data? {
        store.data(forKey: key)
    }

    func set(_ data: Data?, forKey key: String) {
        if let data {
            store.set(data, forKey: key)
        } else {
            store.removeObject(forKey: key)
        }
    }

    @discardableResult
    func synchronize() -> Bool {
        store.synchronize()
    }
}

final class InMemoryKeyValueSync: KeyValueSyncing {
    private(set) var values: [String: Data] = [:]

    func data(forKey key: String) -> Data? { values[key] }

    func set(_ data: Data?, forKey key: String) {
        values[key] = data
    }

    @discardableResult
    func synchronize() -> Bool { true }
}

enum CloudKeys {
    static let archive = "archive.v1"
    static let casePrefix = "case."

    static func caseKey(_ caseID: String) -> String { casePrefix + caseID }

    static func caseID(fromKey key: String) -> String? {
        key.hasPrefix(casePrefix) ? String(key.dropFirst(casePrefix.count)) : nil
    }
}

enum SyncCoding {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

/// Oyun durumunu hem cihazda hem iCloud'da tutar. Okurken hangisi daha yeniyse onu verir.
final class SyncedGameStorage: GameStorage {
    private let local: GameStorage
    private let cloud: KeyValueSyncing

    init(local: GameStorage, cloud: KeyValueSyncing) {
        self.local = local
        self.cloud = cloud
    }

    func load(caseID: String) -> GameState? {
        let localState = local.load(caseID: caseID)
        let cloudState = cloud.data(forKey: CloudKeys.caseKey(caseID)).flatMap {
            try? SyncCoding.decoder().decode(GameState.self, from: $0)
        }
        switch (localState, cloudState) {
        case let (l?, c?):
            return (c.updatedAt ?? .distantPast) > (l.updatedAt ?? .distantPast) ? c : l
        case let (l?, nil):
            return l
        case let (nil, c?):
            return c
        case (nil, nil):
            return nil
        }
    }

    func save(_ state: GameState) {
        local.save(state)
        if let data = try? SyncCoding.encoder().encode(state) {
            cloud.set(data, forKey: CloudKeys.caseKey(state.caseID))
        }
    }

    func delete(caseID: String) {
        local.delete(caseID: caseID)
        cloud.set(nil, forKey: CloudKeys.caseKey(caseID))
    }
}
