import Foundation

struct HTMLDocument: Equatable {
    let name: String
    let source: String
    let canPreview: Bool

    init(source: String, hint: String = "", fenceClosed: Bool = true) {
        self.source = source
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.startsDocument(text) {
            canPreview = Self.isCompleteDocument(text)
        } else {
            canPreview = fenceClosed && text.range(
                of: "<(style|script)\\b[^>]*>(?:(?!</\\1\\s*>)[\\s\\S])*$",
                options: [.regularExpression, .caseInsensitive]
            ) == nil
        }
        let filename = hint.split(whereSeparator: \.isWhitespace)
            .map { $0.replacingOccurrences(of: "filename=", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
            .first { $0.range(of: "^[A-Za-z0-9._-]{1,60}\\.html?$", options: [.regularExpression, .caseInsensitive]) != nil }
        name = filename ?? "index.html"
    }

    static func isCompleteDocument(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return startsDocument(text) &&
            text.range(of: "</html\\s*>$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func startsDocument(_ value: String) -> Bool {
        value.range(of: "^\\s*<(?:!doctype\\s+html\\b|html[\\s>])", options: [.regularExpression, .caseInsensitive]) != nil
    }
}

enum ReplyBlock: Equatable {
    case prose(String)
    case code(language: String, source: String)
    case html(HTMLDocument)

    static func parse(_ reply: String) -> [ReplyBlock] {
        let text = reply.replacingOccurrences(of: "\r\n", with: "\n")
        if HTMLDocument.startsDocument(text) { return [.html(HTMLDocument(source: text))] }
        let lines = text.components(separatedBy: "\n")
        var blocks: [ReplyBlock] = []
        var content: [String] = []
        var fence: (marker: Character, count: Int, info: String)?

        func appendProse() {
            if !content.isEmpty { blocks.append(.prose(content.joined(separator: "\n"))) }
            content.removeAll(keepingCapacity: true)
        }

        func appendCode(_ info: String, fenceClosed: Bool = true) {
            let code = content.joined(separator: "\n")
            let language = info.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
            if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                (["html", "htm", "text/html"].contains(language.lowercased()) || HTMLDocument.startsDocument(code)) {
                blocks.append(.html(HTMLDocument(source: code, hint: info, fenceClosed: fenceClosed)))
            } else {
                blocks.append(.code(language: language, source: code))
            }
            content.removeAll(keepingCapacity: true)
        }

        for line in lines {
            let stripped = line.trimmingCharacters(in: .whitespaces)
            if let opened = fence {
                let count = stripped.prefix { $0 == opened.marker }.count
                if count >= opened.count && stripped.count == count {
                    appendCode(opened.info)
                    fence = nil
                } else { content.append(line) }
            } else if let marker = stripped.first, marker == "`" || marker == "~" {
                let count = stripped.prefix { $0 == marker }.count
                if count >= 3 && !stripped.dropFirst(count).contains(marker) {
                    appendProse()
                    fence = (marker, count, String(stripped.dropFirst(count)).trimmingCharacters(in: .whitespaces))
                } else { content.append(line) }
            } else { content.append(line) }
        }
        if let opened = fence { appendCode(opened.info, fenceClosed: false) } else { appendProse() }
        return blocks
    }
}
