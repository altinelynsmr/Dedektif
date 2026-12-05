import Foundation

/// İpucunun nereden geldiği. Kartların rengi, mühür metni ve defter filtresi buna göre belirlenir.
enum ClueKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case scene
    case location
    case interrogation

    var id: String { rawValue }

    var label: String {
        switch self {
        case .scene: return L("Olay yeri")
        case .location: return L("İnceleme")
        case .interrogation: return L("Sorgu")
        }
    }

    var stamp: String {
        switch self {
        case .scene: return L("OLAY YERİ")
        case .location: return L("İNCELEME")
        case .interrogation: return L("SORGU")
        }
    }

    var symbol: String {
        switch self {
        case .scene: return "camera.viewfinder"
        case .location: return "magnifyingglass"
        case .interrogation: return "person.wave.2"
        }
    }
}

/// Olay yeri fotoğrafındaki bir nokta. Koordinatlar 360 x 240'lık sahne uzayındadır.
struct ScenePoint: Hashable, Codable {
    let x: Double
    let y: Double
}

/// Oyuncunun bir hamle harcayarak açabildiği tek bir bilgi parçası.
struct Clue: Identifiable, Hashable, Codable {
    let id: String
    let kind: ClueKind
    let title: String
    let body: String
    /// Doğru şüpheliyle birlikte seçildiğinde suçlamayı kazandıran delil mi?
    var isKey: Bool = false
    /// Sorgu ipuçlarında ifadeyi veren şüpheli.
    var suspectID: String? = nil
    /// Sorgu ipuçlarının açılma sırası (aynı şüpheli içinde, 1'den başlar).
    var order: Int = 0
    /// Olay yeri ipuçlarının fotoğraftaki konumu.
    var hotspot: ScenePoint? = nil

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, body, isKey, suspectID, order, hotspot
    }

    init(id: String, kind: ClueKind, title: String, body: String, isKey: Bool = false,
         suspectID: String? = nil, order: Int = 0, hotspot: ScenePoint? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.isKey = isKey
        self.suspectID = suspectID
        self.order = order
        self.hotspot = hotspot
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(ClueKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        body = try c.decode(String.self, forKey: .body)
        isKey = try c.decodeIfPresent(Bool.self, forKey: .isKey) ?? false
        suspectID = try c.decodeIfPresent(String.self, forKey: .suspectID)
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        hotspot = try c.decodeIfPresent(ScenePoint.self, forKey: .hotspot)
    }
}

struct Suspect: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let role: String
    let bio: String
    let colorHex: UInt32

    /// Avatarda gösterilen baş harf ("Dr. ", "Av. ", "Prof. " gibi unvanları atlar).
    var initial: String {
        var trimmed = name
        for prefix in ["Dr. ", "Av. ", "Prof. ", "Kaptan ", "Captain ", "Atty. "] where trimmed.hasPrefix(prefix) {
            trimmed = String(trimmed.dropFirst(prefix.count))
        }
        return String(trimmed.prefix(1))
    }
}

/// Bitiş ekranında hamle sayısına göre verilen unvan.
struct Rank: Hashable, Codable {
    let maxMoves: Int
    let title: String
}

// MARK: - Sahne

/// Olay yeri fotoğrafındaki pencere.
struct SceneWindow: Hashable, Codable {
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    /// rain, snow, night, stars, day, sea, seaNight, city, fog
    let weather: String
}

/// Sahneye yerleştirilmiş tek bir dekor parçası. `kind` SceneArtist'teki çizimlerden birine karşılık gelir.
struct SceneProp: Hashable, Codable {
    let kind: String
    let x: Double
    let y: Double
    var s: Double? = nil
    var r: Double? = nil
    var c: UInt32? = nil

    var scale: Double { s ?? 1 }
    var rotation: Double { r ?? 0 }
}

/// Bir vakanın olay yeri fotoğrafının tarifi. Çizimi SceneArtist yapar.
struct SceneSpec: Hashable, Codable {
    /// Duvarın üst ve alt rengi.
    let wall: [UInt32]
    /// Zeminin üst ve alt rengi.
    let floor: [UInt32]
    /// Duvarla zeminin birleştiği yükseklik.
    let horizon: Double
    var rug: UInt32? = nil
    var window: SceneWindow? = nil
    let props: [SceneProp]
}

// MARK: - Vaka

/// Tek bir vakanın bütün içeriği. Vakalar Resources/cases.json dosyasından yüklenir.
struct CaseFile: Identifiable, Codable {
    let id: String
    let number: String
    /// 1: kolay, 2: orta, 3: zor
    let difficulty: Int
    /// Suçlama ekranındaki soru, ör. "Katil kim?", "Hırsız kim?"
    let question: String
    let title: String
    let place: String
    let summary: String
    let photoCaption: String
    let scene: SceneSpec
    let suspects: [Suspect]
    let clues: [Clue]
    let killerID: String
    let solutionTitle: String
    let solution: String
    let coldCaseHint: String
    let ranks: [Rank]
    let fallbackRank: String

    func clue(_ id: String) -> Clue? {
        clues.first { $0.id == id }
    }

    func suspect(_ id: String) -> Suspect? {
        suspects.first { $0.id == id }
    }

    var sceneClues: [Clue] {
        clues.filter { $0.kind == .scene }
    }

    var locationClues: [Clue] {
        clues.filter { $0.kind == .location }
    }

    func statements(for suspectID: String) -> [Clue] {
        clues
            .filter { $0.kind == .interrogation && $0.suspectID == suspectID }
            .sorted { $0.order < $1.order }
    }

    func rank(forMoves moves: Int) -> String {
        let sorted = ranks.sorted { $0.maxMoves < $1.maxMoves }
        return sorted.first { moves <= $0.maxMoves }?.title ?? fallbackRank
    }

    var difficultyLabel: String {
        switch difficulty {
        case ...1: return L("Kolay")
        case 2: return L("Orta")
        default: return L("Zor")
        }
    }
}
