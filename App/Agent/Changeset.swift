import Foundation

/// Vorschlag des Agenten. Wird erst nach Freigabe angewendet.
struct Changeset: Codable, Equatable {
    struct Create: Codable, Equatable { var deck: String; var notetype: String; var fields: [String]; var tags: [String] }
    struct Update: Codable, Equatable { var note_id: String; var fields: [String]; var tags: [String] }
    struct Move: Codable, Equatable { var note_id: String; var deck: String }
    struct Change: Codable, Equatable { var key: String; var deck: String; var value: String }
    struct Destination: Codable, Equatable { let id: String; let destination: String }
    var message = ""
    var create: [Create] = []
    var update: [Update] = []
    var move: [Move] = []
    var delete: [String] = []
    var settings: [Change] = []
    /// Nur bei Pip. IDs bezeichnen Einträge des jeweiligen, lokal geprüften Inventars.
    var organize: [Destination]?
    /// Kürzel wie [Q3:12] gehören in die Antwort, nicht auf Karten.
    var withoutSources: Changeset {
        var copy = self
        for i in copy.create.indices { copy.create[i].fields = copy.create[i].fields.map(ShelfSource.stripped) }
        for i in copy.update.indices { copy.update[i].fields = copy.update[i].fields.map(ShelfSource.stripped) }
        return copy
    }
    var count: Int { create.count + update.count + move.count + delete.count + settings.count }

    /// "message" steht vorn, damit die Antwort beim Mitlesen zuerst kommt.
    static let schema = format(organize: false)
    static let pipSchema = format(organize: true)
    private static func format(organize: Bool) -> String {
        let text = #"{"type":"string"}"#
        func list(_ item: String) -> String { "{\"type\":\"array\",\"items\":\(item)}" }
        func object(_ properties: KeyValuePairs<String, String>, extra: Bool = false) -> String {
            var fields = properties.map { ($0.key, $0.value) }
            if extra { fields.append(("organize", list(object(["id": text, "destination": text])))) }
            let body = fields.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",")
            let keys = fields.map { "\"\($0.0)\"" }.joined(separator: ",")
            return "{\"type\":\"object\",\"additionalProperties\":false,\"properties\":{\(body)},\"required\":[\(keys)]}"
        }
        return object([
            "message": text,
            "create": list(object(["deck": text, "notetype": text, "fields": list(text), "tags": list(text)])),
            "update": list(object(["note_id": text, "fields": list(text), "tags": list(text)])),
            "move": list(object(["note_id": text, "deck": text])),
            "delete": list(text),
            "settings": list(object(["key": text, "deck": text, "value": text])),
        ], extra: organize)
    }
}

/// Liest aus unvollständigem JSON, was schon da ist.
enum PartialAnswer {
    static func message(in json: String) -> String? {
        guard let key = json.range(of: "\"message\"") else { return nil }
        var rest = json[key.upperBound...].drop { $0.isWhitespace || $0 == ":" }
        guard rest.first == "\"" else { return nil }
        rest = rest.dropFirst()
        var text = "", index = rest.startIndex
        while index < rest.endIndex {
            let c = rest[index]
            if c == "\"" { break }
            guard c == "\\" else { text.append(c); index = rest.index(after: index); continue }
            let next = rest.index(after: index)
            guard next < rest.endIndex else { break }
            if rest[next] == "u" {
                guard let end = rest.index(next, offsetBy: 5, limitedBy: rest.endIndex),
                      let code = UInt16(rest[rest.index(after: next)..<end], radix: 16) else { break }
                if let scalar = Unicode.Scalar(code) { text.unicodeScalars.append(scalar) }
                index = end
            } else {
                text.append(["n": "\n", "t": "\t", "r": "\r"][rest[next]] ?? rest[next])
                index = rest.index(after: next)
            }
        }
        return text
    }

    /// Zahl der Änderungen, die schon angekommen sind.
    static func changes(in json: String) -> Int {
        ["\"notetype\"", "\"note_id\"", "\"key\""].reduce(0) { $0 + json.components(separatedBy: $1).count - 1 }
    }
}
