import Foundation

/// Oyundaki vakalar. İçerik Resources/cases.json dosyasındadır; yeni vaka eklemek için o dosyaya bir kayıt eklemek yeterli.
enum CaseLibrary {
    private struct Payload: Decodable {
        let version: Int
        let cases: [CaseFile]
    }

    /// Vakalar, dosyadaki sırayla. Sıra, açılma sırasıdır.
    static let all: [CaseFile] = load()

    /// İlk vaka (Kandilli). Testlerde ve önizlemelerde kullanılır.
    static var kandilli: CaseFile { all[0] }

    static func file(id: String) -> CaseFile? {
        all.first { $0.id == id }
    }

    static func index(of id: String) -> Int? {
        all.firstIndex { $0.id == id }
    }

    /// Telefon Türkçe ise cases.json, diğer dillerde cases-en.json. Vaka ve ipucu kimlikleri iki dosyada da aynıdır.
    static var resourceName: String {
        AppLanguage.isTurkish ? "cases" : "cases-en"
    }

    /// Vaka dosyasını uygulama paketinden okur. Testlerde de uygulama paketi kullanılır.
    static func load(from data: Data? = nil) -> [CaseFile] {
        let candidate: Data?
        if let data {
            candidate = data
        } else if let url = Bundle.main.url(forResource: resourceName, withExtension: "json")
                    ?? Bundle.main.url(forResource: "cases", withExtension: "json") {
            candidate = try? Data(contentsOf: url)
        } else {
            candidate = nil
        }
        guard let source = candidate else {
            assertionFailure("cases.json uygulama paketinde bulunamadı. Dosyanın Dedektif hedefine ekli olduğundan emin ol.")
            return []
        }
        do {
            return try JSONDecoder().decode(Payload.self, from: source).cases
        } catch {
            assertionFailure("cases.json okunamadı: \(error)")
            return []
        }
    }
}
