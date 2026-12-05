import Foundation

/// Oyunun ayarlanabilir kuralları. Testlerde farklı değerlerle kurulabilir.
struct GameRules: Equatable {
    /// Aynı anda biriktirilebilecek en fazla hamle.
    var maxEnergy: Int
    /// Bir hamlenin yeniden dolma süresi (saniye).
    var regenInterval: TimeInterval
    /// Vaka soğuk dosyaya dönmeden önceki suçlama hakkı.
    var maxAccusations: Int

    static let standard = GameRules(maxEnergy: 5, regenInterval: 15 * 60, maxAccusations: 2)
}

/// Hamle (enerji) hesabı. Yan etkisi yoktur; her fonksiyon yeni bir durum döndürür.
enum EnergyEngine {

    /// `now` anına kadar dolması gereken hamleleri ekler.
    static func regenerated(_ state: GameState, rules: GameRules, now: Date) -> GameState {
        var s = state
        guard s.energy < rules.maxEnergy else { return s }

        let elapsed = now.timeIntervalSince(s.lastRegen)
        if elapsed < 0 {
            // Cihaz saati geri alınmış: bedava hamle verme, sayacı şimdiden yeniden başlat.
            s.lastRegen = now
            return s
        }

        let gained = Int(elapsed / rules.regenInterval)
        guard gained > 0 else { return s }

        s.energy = min(rules.maxEnergy, s.energy + gained)
        if s.energy >= rules.maxEnergy {
            s.lastRegen = now
        } else {
            s.lastRegen = s.lastRegen.addingTimeInterval(Double(gained) * rules.regenInterval)
        }
        return s
    }

    /// Bir hamle harcar. Çağıran taraf önce `regenerated` ile güncellemeli ve enerjinin > 0 olduğunu doğrulamalı.
    static func spend(_ state: GameState, rules: GameRules, now: Date) -> GameState {
        var s = state
        precondition(s.energy > 0, "Hamle yokken harcama yapılamaz")
        if s.energy >= rules.maxEnergy {
            // Doluyken beklenen süre sayılmaz; geri sayım ilk harcamayla başlar.
            s.lastRegen = now
        }
        s.energy -= 1
        return s
    }

    /// Bir sonraki hamleye kalan süre. Hamleler doluysa nil.
    static func timeUntilNext(_ state: GameState, rules: GameRules, now: Date) -> TimeInterval? {
        guard state.energy < rules.maxEnergy else { return nil }
        let elapsed = max(0, now.timeIntervalSince(state.lastRegen))
        return max(0, rules.regenInterval - elapsed)
    }

    /// Bütün hamlelerin dolmasına kalan süre. Doluysa nil.
    static func timeUntilFull(_ state: GameState, rules: GameRules, now: Date) -> TimeInterval? {
        guard let next = timeUntilNext(state, rules: rules, now: now) else { return nil }
        let remaining = rules.maxEnergy - state.energy - 1
        return next + Double(max(0, remaining)) * rules.regenInterval
    }
}
