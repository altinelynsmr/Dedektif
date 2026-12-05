import Foundation

/// Bitmiş bir vakanın kalıcı kaydı. Vaka sıfırlansa bile arşivde kalır; iCloud ile eşitlenir.
struct ArchiveEntry: Codable, Identifiable, Hashable {
    let id: UUID
    let caseID: String
    let outcome: CaseOutcome
    let moves: Int
    let rank: String?
    let startedAt: Date
    let finishedAt: Date
    /// Açılan ipuçlarının kimlikleri, açılma sırasıyla.
    let collected: [String]
    let accusations: [Accusation]
    /// Ekip vakasıysa diğer dedektiflerin adları. Tek kişilik vakada boş.
    let teammates: [String]

    var isTeam: Bool { !teammates.isEmpty }
    var duration: TimeInterval { finishedAt.timeIntervalSince(startedAt) }

    static func make(from state: GameState, caseFile: CaseFile, teammates: [String] = [],
                     now: Date, id: UUID = UUID()) -> ArchiveEntry? {
        guard let outcome = state.outcome else { return nil }
        return ArchiveEntry(
            id: id,
            caseID: caseFile.id,
            outcome: outcome,
            moves: state.moves,
            rank: outcome == .solved ? caseFile.rank(forMoves: state.moves) : nil,
            startedAt: state.startedAt,
            finishedAt: state.finishedAt ?? now,
            collected: state.collected.map(\.clueID),
            accusations: state.accusations,
            teammates: teammates
        )
    }
}
