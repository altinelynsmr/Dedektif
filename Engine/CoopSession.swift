import Foundation
import GameKit
import Observation

/// Ekip vakasında GameStore'un kaydını Game Center'a yönlendiren depo.
final class CoopStorageBridge: GameStorage {
    private var current: GameState
    var onSave: ((GameState) -> Void)?

    init(initial: GameState) {
        current = initial
    }

    func load(caseID: String) -> GameState? { current }

    func save(_ state: GameState) {
        current = state
        onSave?(state)
    }

    func delete(caseID: String) {}
}

struct TeamMember: Identifiable {
    let id: Int
    let name: String
    let isLocal: Bool
    let isCurrent: Bool
    let statusText: String
}

/// Açık bir ekip vakası: Game Center maçı + ortak defter + yerel GameStore.
@MainActor
@Observable
final class CoopSession: Identifiable {
    let id: String
    let caseFile: CaseFile
    let store: GameStore
    private(set) var match: GKTurnBasedMatch
    private(set) var coop: CoopState
    private(set) var isSaving = false
    var errorMessage: String?

    private let bridge: CoopStorageBridge
    @ObservationIgnored private weak var manager: GameCenterManager?
    @ObservationIgnored private var suppressSync = false

    init(match: GKTurnBasedMatch, state: CoopState, caseFile: CaseFile, manager: GameCenterManager?) {
        self.id = match.matchID
        self.match = match
        self.coop = state
        self.caseFile = caseFile
        self.manager = manager
        let bridge = CoopStorageBridge(initial: state.game)
        self.bridge = bridge
        self.store = GameStore(caseFile: caseFile, rules: CoopState.rules, storage: bridge, notifier: SilentMoveNotifier())
        bridge.onSave = { [weak self] saved in
            self?.storeDidSave(saved)
        }
        applyToStore()
    }

    // MARK: - Okuma

    var localID: String { GKLocalPlayer.local.gamePlayerID }
    var localName: String { GKLocalPlayer.local.displayName }

    var isFinished: Bool {
        coop.game.outcome != nil || match.status == .ended
    }

    var isMyTurn: Bool {
        !isFinished && match.currentParticipant?.player?.gamePlayerID == localID
    }

    var currentPlayerName: String {
        match.currentParticipant?.player?.displayName ?? L("Yeni bir oyuncu")
    }

    var actionsLeft: Int {
        isMyTurn ? store.state.energy : 0
    }

    /// Oyunda kalan (ayrılmamış, daveti reddetmemiş) katılımcı mı?
    nonisolated static func isInPlay(_ participant: GKTurnBasedParticipant) -> Bool {
        participant.matchOutcome == .none && participant.status != .declined && participant.status != .done
    }

    /// Suçlamanın yapılması için gereken onay sayısı: oyunda kalan herkes.
    var requiredApprovals: Int {
        max(1, match.participants.filter(CoopSession.isInPlay).count)
    }

    var hasVoted: Bool {
        coop.proposal?.approvals.contains(localID) ?? false
    }

    var team: [TeamMember] {
        let current = match.currentParticipant
        return match.participants.enumerated().map { index, participant in
            let name = participant.player?.displayName ?? L("Bekleniyor")
            let status: String
            switch participant.status {
            case .invited: status = L("Davet edildi")
            case .matching: status = L("Oyuncu aranıyor")
            case .declined: status = L("Daveti reddetti")
            case .done: status = participant.matchOutcome == .quit ? L("Ayrıldı") : L("Bitti")
            case .active: status = L("Ekipte")
            default: status = ""
            }
            return TeamMember(
                id: index,
                name: name,
                isLocal: participant.player?.gamePlayerID == localID,
                isCurrent: participant == current,
                statusText: status
            )
        }
    }

    // MARK: - Eşitleme

    private func applyToStore() {
        var game = coop.game
        if !isMyTurn { game.energy = 0 }
        suppressSync = true
        store.replaceState(game)
        suppressSync = false
    }

    private func storeDidSave(_ saved: GameState) {
        guard !suppressSync, isMyTurn else { return }
        coop.attributeNewClues(from: saved, to: localName, caseFile: caseFile, now: Date())
        Task { await saveProgress() }
    }

    func saveInitial() async {
        coop.addLog(L("%@ ekip vakasını açtı: %@.", localName, caseFile.title), now: Date())
        await saveProgress()
    }

    func saveProgress() async {
        guard isMyTurn else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await match.saveCurrentTurn(withMatch: coop.encoded())
        } catch {
            errorMessage = L("Kaydedilemedi: %@", GameCenterManager.describe(error))
        }
    }

    func reload(with updated: GKTurnBasedMatch) async {
        match = updated
        if let data: Data = try? await updated.loadMatchData(), let state = CoopState.decode(data) {
            coop = state
        }
        applyToStore()
        if coop.game.outcome != nil {
            manager?.recordFinish(match: match, state: coop)
        }
    }

    func refresh() async {
        await reload(with: match)
    }

    // MARK: - Eylemler

    func endTurn() async {
        guard isMyTurn else { return }
        coop.beginNextTurn(endedBy: localName, now: Date())
        let participants = match.participants
        let me = participants.firstIndex { $0.player?.gamePlayerID == localID } ?? 0
        let order = CoopState.nextOrder(participantCount: participants.count, current: me) {
            CoopSession.isInPlay(participants[$0])
        }
        let next = order.map { participants[$0] }
        match.message = L("Sıra sende: %@", caseFile.title)
        isSaving = true
        defer { isSaving = false }
        do {
            try await match.endTurn(withNextParticipants: next, turnTimeout: GKTurnTimeoutDefault, match: coop.encoded())
            applyToStore()
            await manager?.refreshMatches()
        } catch {
            errorMessage = L("Sıra devredilemedi: %@", GameCenterManager.describe(error))
        }
    }

    func addNote(_ text: String) async {
        guard isMyTurn, coop.addNote(text, authorID: localID, author: localName, now: Date()) else { return }
        await saveProgress()
    }

    /// Suçlama önerir. Tek kişi kaldıysa hemen sonuçlanır.
    func propose(suspectID: String, evidenceID: String) async -> AccusationVerdict? {
        guard isMyTurn,
              let result = coop.propose(suspectID: suspectID, evidenceID: evidenceID, by: localID, name: localName,
                                        requiredApprovals: requiredApprovals, caseFile: caseFile, now: Date())
        else { return nil }
        return await handle(result)
    }

    func vote(approve: Bool) async -> AccusationVerdict? {
        guard isMyTurn,
              let result = coop.vote(approve: approve, by: localID, name: localName,
                                     requiredApprovals: requiredApprovals, now: Date())
        else { return nil }
        return await handle(result)
    }

    private func handle(_ result: VoteResult) async -> AccusationVerdict? {
        switch result {
        case .approved(let suspectID, let evidenceID):
            return await resolve(suspectID: suspectID, evidenceID: evidenceID)
        case .pending, .rejected:
            await saveProgress()
            return nil
        }
    }

    private func resolve(suspectID: String, evidenceID: String) async -> AccusationVerdict? {
        suppressSync = true
        let result = store.accuse(suspectID: suspectID, evidenceID: evidenceID)
        suppressSync = false
        coop.game = store.state
        coop.proposal = nil
        guard let verdict = result else {
            await saveProgress()
            return nil
        }
        let suspectName = caseFile.suspect(suspectID)?.name ?? suspectID
        switch verdict {
        case .solved:
            coop.addLog(L("Ekibin suçlaması: %@. Vaka çözüldü!", suspectName), now: Date())
        case .coldCase:
            coop.addLog(L("Ekibin suçlaması: %@. Savcı reddetti; dosya soğudu.", suspectName), now: Date())
        case .rejectedWeakEvidence, .rejectedWrongSuspect:
            coop.addLog(L("Ekibin suçlaması: %@. Savcı reddetti.", suspectName), now: Date())
        }

        if verdict.endsCase {
            let won = coop.game.outcome == .solved
            for participant in match.participants where participant.matchOutcome == .none {
                participant.matchOutcome = won ? .won : .lost
            }
            isSaving = true
            defer { isSaving = false }
            do {
                try await match.endMatchInTurn(withMatch: coop.encoded())
                manager?.recordFinish(match: match, state: coop)
                await manager?.refreshMatches()
            } catch {
                errorMessage = L("Vaka kapatılamadı: %@", GameCenterManager.describe(error))
            }
        } else {
            await saveProgress()
        }
        return verdict
    }

    /// Ekipten ayrılır.
    func leave() async {
        isSaving = true
        defer { isSaving = false }
        do {
            if isMyTurn {
                let participants = match.participants
                let me = participants.firstIndex { $0.player?.gamePlayerID == localID } ?? 0
                let order = CoopState.nextOrder(participantCount: participants.count, current: me) {
                    $0 != me && CoopSession.isInPlay(participants[$0])
                }
                coop.addLog(L("%@ ekipten ayrıldı.", localName), now: Date())
                if order.isEmpty {
                    for participant in participants where participant.matchOutcome == .none {
                        participant.matchOutcome = .quit
                    }
                    try await match.endMatchInTurn(withMatch: coop.encoded())
                } else {
                    try await match.participantQuitInTurn(
                        with: .quit,
                        nextParticipants: order.map { participants[$0] },
                        turnTimeout: GKTurnTimeoutDefault,
                        match: coop.encoded()
                    )
                }
            } else {
                try await match.participantQuitOutOfTurn(with: .quit)
            }
            manager?.closeSession()
            await manager?.refreshMatches()
        } catch {
            errorMessage = L("Ayrılamadın: %@", GameCenterManager.describe(error))
        }
    }
}
