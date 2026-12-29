import Foundation

/// Edita o texto porque o `JSONSerialization` mudaria a ordem e a formatação do arquivo inteiro.
enum JSONFieldEditor {
    enum Failure: Error { case notAnObject, unexpectedChange }

    static func object(in data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.notAnObject }
        return object
    }

    static func set(_ key: String, to value: [String: Any]?, in data: Data) throws -> Data {
        var expected = try object(in: data)
        expected[key] = value

        var scanner = FieldScanner(bytes: Array(data))
        let (bodyStart, fields) = try scanner.scan()
        let index = fields.firstIndex { $0.key == key }
        var result = scanner.bytes

        if let value {
            let json = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
            let field = Data("\"\(key)\": ".utf8) + json
            if let index {
                result.replaceSubrange(fields[index].range, with: field)
            } else {
                let ending = fields.isEmpty ? "\n" : ","
                result.insert(contentsOf: Data("\n  ".utf8) + field + Data(ending.utf8), at: bodyStart)
            }
        } else if let index {
            result.removeSubrange(rangeWithComma(of: index, in: fields))
        }

        // Rede de segurança: nunca devolve um arquivo em que outro campo mudou.
        let edited = Data(result)
        guard NSDictionary(dictionary: try object(in: edited)).isEqual(to: expected) else { throw Failure.unexpectedChange }
        return edited
    }

    private static func rangeWithComma(of index: Int, in fields: [FieldScanner.Field]) -> Range<Int> {
        let range = fields[index].range
        if index + 1 < fields.count { return range.lowerBound..<fields[index + 1].range.lowerBound }
        if index > 0 { return fields[index - 1].range.upperBound..<range.upperBound }
        return range
    }
}

private struct FieldScanner {
    struct Field {
        let key: String
        let range: Range<Int>
    }

    /// Lista, e não texto: em um texto, "\r\n" conta como um caractere só.
    private static let whitespace: Set<Character> = [" ", "\t", "\r", "\n"]

    let bytes: [UInt8]
    private var position = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    private var current: Character? {
        position < bytes.count ? Character(UnicodeScalar(bytes[position])) : nil
    }

    mutating func scan() throws -> (bodyStart: Int, fields: [Field]) {
        skipWhitespace()
        try consume("{")
        let bodyStart = position
        var fields: [Field] = []
        skipWhitespace()
        while current != "}" {
            let start = position
            let key = try readString()
            skipWhitespace()
            try consume(":")
            skipWhitespace()
            try skipValue()
            fields.append(Field(key: key, range: start..<position))
            skipWhitespace()
            if current == "," { position += 1 }
            skipWhitespace()
        }
        return (bodyStart, fields)
    }

    private mutating func consume(_ expected: Character) throws {
        guard current == expected else { throw JSONFieldEditor.Failure.notAnObject }
        position += 1
    }

    private mutating func skipWhitespace() {
        while let character = current, Self.whitespace.contains(character) { position += 1 }
    }

    private mutating func readString() throws -> String {
        try consume("\"")
        let start = position
        while let character = current, character != "\"" {
            position += character == "\\" ? 2 : 1
        }
        let end = position
        try consume("\"")
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }

    private mutating func skipValue() throws {
        var depth = 0
        while let character = current {
            if depth == 0, character == "," || Self.whitespace.contains(character) { return }
            switch character {
            case "\"":
                _ = try readString()
                continue
            case "{", "[":
                depth += 1
            case "}", "]":
                if depth == 0 { return }
                depth -= 1
            default:
                break
            }
            position += 1
        }
    }
}
