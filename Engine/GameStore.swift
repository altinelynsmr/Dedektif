import Foundation
import Observation

/// Bir eylemin (fotoğraf, sorgu, inceleme) sonucu.
enum ActionOutcome: Equatable {
    /// Yeni ipucu açıldı, bir hamle harcandı.
    case revealed(Clue)
    /// Bu ipucu zaten defterde; hamle harcanmadı.
    case alreadyKnown(Clue)
    /// Hamle kalmadı; bir sonrakine kalan süre.
    case outOfMoves(wait: TimeInterval)
    /// Vaka bitti, yeni ipucu açılamaz.
    case caseClosed
    /// Geçersiz istek (bilinmeyen ipucu, sırası gelmemiş ifade vb.).
    case unavailable
}

/// Bir suçlamanın sonucu.
enum AccusationVerdict: Equatable {
    case solved(rank: String, moves: Int)
    case rejectedWeakEvidence(accusationsLeft: Int)
    case rejectedWrongSuspect(suspectName: String, accusationsLeft: Int)
    case coldCase

    var endsCase: Bool {
        switch self {
        case .solved, .coldCase: return true
        case .rejectedWeakEvidence, .rejectedWrongSuspect: return false
        }
    }
}

/// Oyunun tek doğruluk kaynağı. Bütün kurallar burada uygulanır; görünümler yalnızca okur ve eylem çağırır.
@MainActor
@Observable
final class GameStore {
    let caseFile: CaseFile
    let rules: GameRules
    private(set) var state: GameState

    private let storage: GameStorage
    private let notifier: MoveNotifying
    private let clock: () -> Date
    /// Vaka bittiğinde (çözüldü ya da soğudu) bir kez çağrılır; arşive kayıt için.
    private let onFinish: ((GameState) -> Void)?

    init(
        caseFile: CaseFile,
        rules: GameRules = .standard,
        storage: GameStorage,
        notifier: MoveNotifying,
        clock: @escaping () -> Date = { Date() },
        onFinish: ((GameState) -> Void)? = nil
    ) {
        self.caseFile = caseFile
        self.rules = rules
        self.storage = storage
        self.notifier = notifier
        self.clock = clock
        self.onFinish = onFinish

        let date = clock()
        let loaded = storage.load(caseID: caseFile.id).flatMap {
            GameStore.sanitize($0, for: caseFile, rules: rules)
        }
        let initial = loaded ?? GameState.fresh(caseID: caseFile.id, rules: rules, now: date)
        self.state = EnergyEngine.regenerated(initial, rules: rules, now: date)
    }

    // MARK: - Okuma

    var isFinished: Bool { state.outcome != nil }

    var collectedClues: [Clue] {
        state.collected.compactMap { caseFile.clue($0.clueID) }
    }

    func isCollected(_ clueID: String) -> Bool {
        state.has(clueID)
    }

    func record(for clueID: String) -> CollectedClue? {
        state.record(for: clueID)
    }

    /// Ekranda gösterilecek hamle sayısı (durumu değiştirmeden hesaplanır).
    func displayedEnergy(at date: Date) -> Int {
        EnergyEngine.regenerated(state, rules: rules, now: date).energy
    }

    func timeUntilNextMove(at date: Date) -> TimeInterval? {
        let s = EnergyEngine.regenerated(state, rules: rules, now: date)
        return EnergyEngine.timeUntilNext(s, rules: rules, now: date)
    }

    func nextStatement(for suspectID: String) -> Clue? {
        caseFile.statements(for: suspectID).first { !state.has($0.id) }
    }

    func statementsHeard(for suspectID: String) -> [Clue] {
        caseFile.statements(for: suspectID).filter { state.has($0.id) }
    }

    func mark(for suspectID: String) -> SuspicionMark? {
        state.marks[suspectID]
    }

    func note(for suspectID: String) -> String {
        state.notes[suspectID] ?? ""
    }

    var rank: String? {
        state.outcome == .solved ? caseFile.rank(forMoves: state.moves) : nil
    }

    // MARK: - Eylemler

    /// Zamanı ilerletir; dolan hamleleri ekler. Bir şey değiştiyse kaydeder.
    func refresh() {
        let updated = EnergyEngine.regenerated(state, rules: rules, now: clock())
        guard updated != state else { return }
        state = updated
        persist()
    }

    /// Olay yeri ya da inceleme ipucunu açar.
    @discardableResult
    func reveal(clueID: String) -> ActionOutcome {
        guard let clue = caseFile.clue(clueID) else { return .unavailable }
        if state.has(clueID) { return .alreadyKnown(clue) }
        guard !isFinished else { return .caseClosed }

        // Sorgular sırayla açılır: ikinci ifade, birinci duyulmadan alınamaz.
        if clue.kind == .interrogation {
            guard let suspectID = clue.suspectID, nextStatement(for: suspectID)?.id == clue.id else {
                return .unavailable
            }
        }

        let date = clock()
        var s = EnergyEngine.regenerated(state, rules: rules, now: date)
        guard s.energy > 0 else {
            if s != state { state = s; persist() }
            let wait = EnergyEngine.timeUntilNext(s, rules: rules, now: date) ?? 0
            return .outOfMoves(wait: wait)
        }

        s = EnergyEngine.spend(s, rules: rules, now: date)
        s.moves += 1
        s.collected.append(CollectedClue(clueID: clue.id, collectedAt: date, moveNumber: s.moves))
        state = s
        persist()
        scheduleNotification()
        return .revealed(clue)
    }

    /// Şüpheliden bir sonraki ifadeyi alır.
    @discardableResult
    func interrogate(suspectID: String) -> ActionOutcome {
        guard let next = nextStatement(for: suspectID) else {
            return isFinished ? .caseClosed : .unavailable
        }
        return reveal(clueID: next.id)
    }

    /// Suçlama yapar. Geçersiz girişte (bilinmeyen şüpheli, defterde olmayan delil, bitmiş vaka) nil döner.
    func accuse(suspectID: String, evidenceID: String) -> AccusationVerdict? {
        guard !isFinished,
              let suspect = caseFile.suspect(suspectID),
              let evidence = caseFile.clue(evidenceID),
              state.has(evidenceID),
              state.accusationsLeft > 0
        else { return nil }

        let date = clock()
        let correct = suspectID == caseFile.killerID && evidence.isKey
        var s = EnergyEngine.regenerated(state, rules: rules, now: date)
        s.accusations.append(Accusation(suspectID: suspectID, evidenceID: evidenceID, date: date, correct: correct))

        let verdict: AccusationVerdict
        if correct {
            s.outcome = .solved
            s.finishedAt = date
            verdict = .solved(rank: caseFile.rank(forMoves: s.moves), moves: s.moves)
        } else {
            s.accusationsLeft -= 1
            if s.accusationsLeft <= 0 {
                s.outcome = .cold
                s.finishedAt = date
                verdict = .coldCase
            } else if suspectID == caseFile.killerID {
                verdict = .rejectedWeakEvidence(accusationsLeft: s.accusationsLeft)
            } else {
                verdict = .rejectedWrongSuspect(suspectName: suspect.name, accusationsLeft: s.accusationsLeft)
            }
        }

        state = s
        persist()
        if verdict.endsCase {
            notifier.cancelPending()
            onFinish?(state)
        }
        return verdict
    }

    /// Aynı işarete tekrar dokunmak işareti kaldırır.
    func toggleMark(_ mark: SuspicionMark, for suspectID: String) {
        guard caseFile.suspect(suspectID) != nil else { return }
        if state.marks[suspectID] == mark {
            state.marks[suspectID] = nil
        } else {
            state.marks[suspectID] = mark
        }
        persist()
    }

    func setNote(_ text: String, for suspectID: String) {
        guard caseFile.suspect(suspectID) != nil else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let newValue: String? = trimmed.isEmpty ? nil : String(text.prefix(2000))
        guard state.notes[suspectID] != newValue else { return }
        state.notes[suspectID] = newValue
        persist()
    }

    func reset() {
        storage.delete(caseID: caseFile.id)
        notifier.cancelPending()
        state = GameState.fresh(caseID: caseFile.id, rules: rules, now: clock())
        persist()
    }

    /// Depodaki kayıt (ör. iCloud'dan gelen) bizimkinden yeniyse onu alır.
    func reloadFromStorage() {
        guard let loaded = storage.load(caseID: caseFile.id),
              let clean = GameStore.sanitize(loaded, for: caseFile, rules: rules)
        else { return }
        let incoming = clean.updatedAt ?? .distantPast
        let current = state.updatedAt ?? .distantPast
        guard incoming > current else { return }
        state = EnergyEngine.regenerated(clean, rules: rules, now: clock())
    }

    /// Durumu dışarıdan (ör. ekip vakasında Game Center'dan) değiştirir. Kaydetmez.
    func replaceState(_ newState: GameState) {
        guard newState != state else { return }
        state = newState
    }

    // MARK: - Bildirimler

    func enableNotifications() async -> Bool {
        let granted = await notifier.requestAuthorization()
        if granted { scheduleNotification() }
        return granted
    }

    func disableNotifications() {
        notifier.cancelPending()
    }

    func scheduleNotification() {
        guard !isFinished,
              let wait = EnergyEngine.timeUntilNext(state, rules: rules, now: clock())
        else {
            notifier.cancelPending()
            return
        }
        notifier.scheduleNextMove(in: wait, caseTitle: caseFile.title)
    }

    // MARK: - Önsezi

    /// Oyuncuyu çözüme bir adım yaklaştıran kısa yönlendirme. Henüz açılmamış ilk kilit delili işaret eder;
    /// hepsi açıldıysa vakanın genel ipucunu verir. Saf hesap: durumu değiştirmez.
    func nextHunch() -> String {
        let missing = caseFile.clues.filter { $0.isKey && !state.has($0.id) }
        let order: [ClueKind] = [.scene, .location, .interrogation]
        let target = order.lazy.compactMap { kind in missing.first { $0.kind == kind } }.first
        guard let clue = target else {
            return L("Önsezin: Elindeki deliller yeterli. %@", caseFile.coldCaseHint)
        }
        switch clue.kind {
        case .scene:
            return L("Önsezin: Olay yeri fotoğrafındaki “%@” ayrıntısı düşündüğünden önemli.", clue.title)
        case .location:
            return L("Önsezin: “%@” incelenmeden bu dosya kapanmaz.", clue.title)
        case .interrogation:
            let name = clue.suspectID.flatMap { caseFile.suspect($0)?.name } ?? "?"
            return L("Önsezin: %@ bildiğinden fazlasını saklıyor. Sorgulamaya devam et.", name)
        }
    }

    /// Önsezi verir ve kaydeder. Hamle harcamaz.
    @discardableResult
    func revealHunch() -> String {
        let text = nextHunch()
        state.hintsUsed = (state.hintsUsed ?? 0) + 1
        state.lastHunch = text
        persist()
        return text
    }

    /// Ödüllü reklamla kazanılan hamle. Hamleler doluysa bir şey yapmaz.
    @discardableResult
    func grantBonusMove() -> Bool {
        var s = EnergyEngine.regenerated(state, rules: rules, now: clock())
        guard s.energy < rules.maxEnergy, !isFinished else { return false }
        s.energy += 1
        if s.energy >= rules.maxEnergy { s.lastRegen = clock() }
        state = s
        persist()
        scheduleNotification()
        return true
    }

    // MARK: - Geliştirici

    func debugGrantMove() {
        var s = EnergyEngine.regenerated(state, rules: rules, now: clock())
        guard s.energy < rules.maxEnergy else { return }
        s.energy += 1
        if s.energy >= rules.maxEnergy { s.lastRegen = clock() }
        state = s
        persist()
        scheduleNotification()
    }

    func debugRefill() {
        state.energy = rules.maxEnergy
        state.lastRegen = clock()
        persist()
        notifier.cancelPending()
    }

    // MARK: - İç işler

    private func persist() {
        state.updatedAt = clock()
        storage.save(state)
    }

    /// Diskten gelen durumu bu vakaya ve kurallara uyar hale getirir; uyumsuzsa nil döner.
    static func sanitize(_ loaded: GameState, for caseFile: CaseFile, rules: GameRules) -> GameState? {
        guard loaded.version == GameState.schemaVersion, loaded.caseID == caseFile.id else { return nil }
        var s = loaded
        var seen = Set<String>()
        s.collected = s.collected.filter { caseFile.clue($0.clueID) != nil && seen.insert($0.clueID).inserted }
        s.marks = s.marks.filter { caseFile.suspect($0.key) != nil }
        s.notes = s.notes.filter { caseFile.suspect($0.key) != nil }
        s.energy = min(max(0, s.energy), rules.maxEnergy)
        s.accusationsLeft = min(max(0, s.accusationsLeft), rules.maxAccusations)
        s.moves = max(s.moves, s.collected.count)
        if s.outcome == nil && s.accusationsLeft == 0 { s.outcome = .cold }
        return s
    }
}

extension GameStore {
    /// SwiftUI önizlemeleri için örnek mağaza: birkaç ipucu açılmış halde.
    static func preview(collected: [String] = ["f1", "s3", "y1"]) -> GameStore {
        let store = GameStore(
            caseFile: CaseLibrary.kandilli,
            rules: GameRules(maxEnergy: 5, regenInterval: 15 * 60, maxAccusations: 2),
            storage: InMemoryGameStorage(),
            notifier: SilentMoveNotifier()
        )
        for id in collected {
            store.debugRefill()
            if let clue = store.caseFile.clue(id), clue.kind == .interrogation, let sid = clue.suspectID {
                store.interrogate(suspectID: sid)
            } else {
                store.reveal(clueID: id)
            }
        }
        return store
    }
}
