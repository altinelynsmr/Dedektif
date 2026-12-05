import Foundation

/// Ekip panosuna bırakılan not.
struct CoopNote: Codable, Hashable, Identifiable {
    let id: UUID
    let authorID: String
    let author: String
    let text: String
    let date: Date
}

/// Ekip günlüğünde bir satır: "Ayşe 'Kasa' ipucunu açtı" gibi.
struct CoopLogEntry: Codable, Hashable, Identifiable {
    let id: UUID
    let date: Date
    let text: String
}

/// Oylanmakta olan suçlama önerisi.
struct CoopProposal: Codable, Hashable {
    let suspectID: String
    let evidenceID: String
    let proposerID: String
    let proposer: String
    var approvals: [String]
}

enum VoteResult: Equatable {
    /// Daha onay bekleniyor.
    case pending(remaining: Int)
    /// Herkes onayladı; suçlama yapılacak.
    case approved(suspectID: String, evidenceID: String)
    /// Biri reddetti; öneri düştü.
    case rejected
}

/// Game Center maçının paylaşılan verisi. Sırası gelen oyuncu değiştirir ve kaydeder.
struct CoopState: Codable, Equatable {
    static let schemaVersion = 1
    static let rules = GameRules(maxEnergy: 2, regenInterval: 60 * 60 * 24 * 365 * 10, maxAccusations: 2)
    static let maxNoteLength = 280
    static let maxLogEntries = 120

    var version: Int = CoopState.schemaVersion
    var caseID: String
    /// Ekibin ortak defteri. `energy` bu turda kalan eylem hakkıdır.
    var game: GameState
    var turn: Int = 1
    /// ipucu kimliği -> açan oyuncunun adı
    var collectedBy: [String: String] = [:]
    var notes: [CoopNote] = []
    var proposal: CoopProposal? = nil
    var log: [CoopLogEntry] = []

    static func fresh(caseID: String, now: Date) -> CoopState {
        CoopState(caseID: caseID, game: GameState.fresh(caseID: caseID, rules: rules, now: now))
    }

    // MARK: - Kodlama

    func encoded() throws -> Data {
        try SyncCoding.encoder().encode(self)
    }

    static func decode(_ data: Data) -> CoopState? {
        guard !data.isEmpty,
              let state = try? SyncCoding.decoder().decode(CoopState.self, from: data),
              state.version == schemaVersion
        else { return nil }
        return state
    }

    // MARK: - Kurallar (saf; testlenebilir)

    mutating func addLog(_ text: String, now: Date) {
        log.append(CoopLogEntry(id: UUID(), date: now, text: text))
        if log.count > CoopState.maxLogEntries {
            log.removeFirst(log.count - CoopState.maxLogEntries)
        }
    }

    /// Yeni açılan ipuçlarını açan kişiye yazar ve günlüğe ekler.
    mutating func attributeNewClues(from updated: GameState, to playerName: String, caseFile: CaseFile, now: Date) {
        for record in updated.collected where collectedBy[record.clueID] == nil {
            collectedBy[record.clueID] = playerName
            let title = caseFile.clue(record.clueID)?.title ?? record.clueID
            addLog(L("%@ “%@” ipucunu açtı.", playerName, title), now: now)
        }
        game = updated
    }

    @discardableResult
    mutating func addNote(_ text: String, authorID: String, author: String, now: Date) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        notes.append(CoopNote(
            id: UUID(), authorID: authorID, author: author,
            text: String(trimmed.prefix(CoopState.maxNoteLength)), date: now
        ))
        return true
    }

    /// Suçlama önerir. Öneren otomatik onaylamış sayılır.
    mutating func propose(suspectID: String, evidenceID: String, by playerID: String, name: String,
                          requiredApprovals: Int, caseFile: CaseFile, now: Date) -> VoteResult? {
        guard proposal == nil, game.outcome == nil, game.has(evidenceID),
              let suspect = caseFile.suspect(suspectID),
              let clue = caseFile.clue(evidenceID)
        else { return nil }
        proposal = CoopProposal(suspectID: suspectID, evidenceID: evidenceID,
                                proposerID: playerID, proposer: name, approvals: [playerID])
        addLog(L("%@, %@ için “%@” deliliyle suçlama önerdi.", name, suspect.name, clue.title), now: now)
        return tally(required: requiredApprovals)
    }

    /// Önerilen suçlamaya oy verir.
    mutating func vote(approve: Bool, by playerID: String, name: String, requiredApprovals: Int, now: Date) -> VoteResult? {
        guard var current = proposal else { return nil }
        if !approve {
            proposal = nil
            addLog(L("%@ suçlama önerisini reddetti.", name), now: now)
            return .rejected
        }
        if !current.approvals.contains(playerID) {
            current.approvals.append(playerID)
            proposal = current
            addLog(L("%@ suçlama önerisini onayladı.", name), now: now)
        }
        return tally(required: requiredApprovals)
    }

    func tally(required: Int) -> VoteResult {
        guard let current = proposal else { return .rejected }
        let remaining = max(0, required - current.approvals.count)
        if remaining == 0 {
            return .approved(suspectID: current.suspectID, evidenceID: current.evidenceID)
        }
        return .pending(remaining: remaining)
    }

    /// Sırayı bir sonraki oyuncuya hazırlar.
    mutating func beginNextTurn(endedBy name: String, now: Date) {
        turn += 1
        game.energy = CoopState.rules.maxEnergy
        addLog(L("%@ sırayı devretti.", name), now: now)
    }

    /// Sıranın kimden sonra kime geçeceği: mevcut oyuncudan sonra gelen, oyunda kalan herkes; en sonda mevcut oyuncu.
    static func nextOrder(participantCount: Int, current: Int, isActive: (Int) -> Bool) -> [Int] {
        guard participantCount > 0 else { return [] }
        var order: [Int] = []
        for step in 1...participantCount {
            let index = (current + step) % participantCount
            if isActive(index) { order.append(index) }
        }
        return order
    }
}
