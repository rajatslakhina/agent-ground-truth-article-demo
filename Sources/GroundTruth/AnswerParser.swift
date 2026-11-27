import Foundation

/// One line of an agent's answer, as the gate sees it.
public struct Statement: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A line starting with `CLAIM:`.
        case claim
        /// Any other non-blank line, including headings and code. It is still checked as a claim,
        /// so an agent can't skip the gate by leaving the prefix off.
        case prose
        /// A line starting with `UNKNOWN:`: the agent says it doesn't know.
        case unknown
    }

    public let kind: Kind
    /// The line's text without its prefix, bullet and `[source: …]` tags.
    public let text: String
    /// Lowercased ids from trailing `[source: a, b]` tags, in order.
    public let sourceIDs: [String]
    /// 1-based line number in the original answer.
    public let line: Int
}

/// Splits an agent's answer into statements.
///
/// Format the agent is asked to use:
///
///     CLAIM: Network calls go through APIClient. [source: adr-0004]
///     UNKNOWN: Does the payments SDK support a second app instance?
///
/// Rules: lines end at LF, CR or CRLF only; blank lines are skipped; every other line is
/// checked, including Markdown headings and code-fence lines and the code between them
/// (the format has no room for code, so an answer with a code block doesn't pass); a leading
/// `- `, `* `, `+ `, `• ` or `1.`/`1)` list marker is removed; prefixes are case-insensitive;
/// `[source: …]` tags are only read at the end of a line; `UNKNOWN:` lines never
/// carry sources. Everything else, headings included, is prose and is checked as a claim.
public enum AnswerParser {
    public static func parse(_ answer: String) -> [Statement] {
        var statements: [Statement] = []
        // Split only where Markdown ends a line (LF, CR, CRLF). Other Unicode separators
        // (U+2028, U+2029, NEL, VT, FF) stay inside the line, as a renderer keeps them,
        // so the gate and a reader agree on where each line ends.
        let rawLines = answer.split(omittingEmptySubsequences: false, whereSeparator: {
            $0 == "\n" || $0 == "\r" || $0 == "\r\n"
        }).map(String.init)
        let lines = rawLines.map { $0.trimmingCharacters(in: .whitespaces) }
        for (offset, trimmed) in lines.enumerated() {
            if trimmed.isEmpty { continue }
            let body = removeBullet(trimmed)
            let number = offset + 1
            if let rest = dropPrefix("UNKNOWN:", from: body) {
                statements.append(Statement(kind: .unknown, text: rest, sourceIDs: [], line: number))
            } else if let rest = dropPrefix("CLAIM:", from: body) {
                let (text, ids) = splitSourceTags(rest)
                statements.append(Statement(kind: .claim, text: text, sourceIDs: ids, line: number))
            } else {
                let (text, ids) = splitSourceTags(body)
                statements.append(Statement(kind: .prose, text: text, sourceIDs: ids, line: number))
            }
        }
        return statements
    }

    /// Removes one list marker: `- `, `* `, `+ `, `• `, or a number followed by `.` or `)` and a space.
    static func removeBullet(_ line: String) -> String {
        for bullet in ["- ", "* ", "+ ", "• "] where line.hasPrefix(bullet) {
            return String(line.dropFirst(bullet.count)).trimmingCharacters(in: .whitespaces)
        }
        let digits = line.prefix(while: { ("0"..."9").contains($0) })
        let rest = line.dropFirst(digits.count)
        if !digits.isEmpty, digits.count <= 3, rest.hasPrefix(". ") || rest.hasPrefix(") ") {
            return String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    static func dropPrefix(_ prefix: String, from line: String) -> String? {
        guard line.count >= prefix.count,
              line.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame else { return nil }
        return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }

    /// Peels `[source: …]` tags off the end of a line. A tag that is malformed
    /// (nested brackets, no ids) stops the peeling and stays part of the text.
    static func splitSourceTags(_ line: String) -> (text: String, ids: [String]) {
        var text = line.trimmingCharacters(in: .whitespaces)
        var ids: [String] = []
        while text.hasSuffix("]"),
              let open = text.range(of: "[source:", options: [.caseInsensitive, .backwards]) {
            let inner = text[open.upperBound..<text.index(before: text.endIndex)]
            if inner.contains("[") || inner.contains("]") { break }
            let found = inner.split(separator: ",")
                .map { SourceRegistry.normalize(String($0)) }
                .filter { !$0.isEmpty }
            if found.isEmpty { break }
            ids.insert(contentsOf: found, at: 0)
            text = String(text[..<open.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return (text, ids)
    }
}
