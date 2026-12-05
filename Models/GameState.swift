import Foundation

/// Oyuncunun bir şüpheli hakkındaki kişisel işareti.
enum SuspicionMark: String, Codable, CaseIterable, Identifiable, Hashable {
    case suspicious
    case unsure
    case cleared

    var id: String { rawValue }

    var label: String {
        switch self {
        case .suspicious: return L("Şüpheli")
        case .unsure: return L("Belirsiz")
        case .cleared: return L("Temiz")
        }
    }
}

enum CaseOutcome: String, Codable, Hashable {
    case solved
    case cold
}

struct CollectedClue: Codable, Hashable {
    let clueID: String
    let collectedAt: Date
    let moveNumber: Int
}

struct Accusation: Codable, Hashable {
    let suspectID: String
    let evidenceID: String
    let date: Date
    let correct: Bool
}

/// Diske yazılan oyun durumu. Saf veridir; kurallar EnergyEngine ve GameStore'dadır.
struct GameState: Codable, Equatable {
    static let schemaVersion = 1

    var version: Int = GameState.schemaVersion
    var caseID: String
    var energy: Int
    /// Enerji yenilenme sayacının başladığı an. Enerji doluyken anlamı yoktur.
    var lastRegen: Date
    var collected: [CollectedClue] = []
    var marks: [String: SuspicionMark] = [:]
    var notes: [String: String] = [:]
    var accusationsLeft: Int
    var accusations: [Accusation] = []
    var moves: Int = 0
    var outcome: CaseOutcome? = nil
    var startedAt: Date
    var finishedAt: Date? = nil
    /// Son değişiklik anı. iCloud ile birleştirirken yeni olan kazanır. Eski kayıtlarda yoktur.
    var updatedAt: Date? = nil
    /// Kullanılan önsezi sayısı ve son önsezinin metni. Eski kayıtlarda yoktur.
    var hintsUsed: Int? = nil
    var lastHunch: String? = nil

    static func fresh(caseID: String, rules: GameRules, now: Date) -> GameState {
        GameState(
            caseID: caseID,
            energy: rules.maxEnergy,
            lastRegen: now,
            accusationsLeft: rules.maxAccusations,
            startedAt: now
        )
    }

    func has(_ clueID: String) -> Bool {
        collected.contains { $0.clueID == clueID }
    }

    func record(for clueID: String) -> CollectedClue? {
        collected.first { $0.clueID == clueID }
    }
}
