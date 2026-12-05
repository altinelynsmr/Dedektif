import Foundation

/// Oyun durumunu saklayan katman. Uygulamada dosya, testlerde bellek kullanılır.
protocol GameStorage: AnyObject {
    func load(caseID: String) -> GameState?
    func save(_ state: GameState)
    func delete(caseID: String)
}

/// Her vakayı Application Support/Cases/<id>.json dosyasına atomik olarak yazar.
final class FileGameStorage: GameStorage {
    let directory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.directory = base.appendingPathComponent("Cases", isDirectory: true)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    private func url(for caseID: String) -> URL {
        directory.appendingPathComponent("\(caseID).json", isDirectory: false)
    }

    func load(caseID: String) -> GameState? {
        let fileURL = url(for: caseID)
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? decoder.decode(GameState.self, from: data)
    }

    func save(_ state: GameState) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try encoder.encode(state)
            try data.write(to: url(for: state.caseID), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            #if DEBUG
            print("Dedektif: kayıt yazılamadı: \(error)")
            #endif
        }
    }

    func delete(caseID: String) {
        try? FileManager.default.removeItem(at: url(for: caseID))
    }
}

/// Önizlemeler ve testler için diske dokunmayan saklama.
final class InMemoryGameStorage: GameStorage {
    private(set) var states: [String: GameState] = [:]
    private(set) var saveCount = 0

    init(states: [String: GameState] = [:]) {
        self.states = states
    }

    func load(caseID: String) -> GameState? {
        states[caseID]
    }

    func save(_ state: GameState) {
        saveCount += 1
        states[state.caseID] = state
    }

    func delete(caseID: String) {
        states[caseID] = nil
    }
}
