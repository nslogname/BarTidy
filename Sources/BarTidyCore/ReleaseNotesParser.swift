import Foundation

/// Structured block parsed from GitHub Release Markdown notes.
public enum ReleaseNotesBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case bulletItem(text: String)
    case numberedItem(number: Int, text: String)
    case codeBlock(language: String?, code: String)
    case paragraph(text: String)
}

/// Zero-dependency Markdown block parser and date formatter for GitHub Release notes.
public enum ReleaseNotesParser {
    /// Splits raw GitHub Release Markdown into displayable blocks without truncating content.
    public static func parse(_ markdown: String) -> [ReleaseNotesBlock] {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [ReleaseNotesBlock] = []
        var paragraphBuffer: [String] = []
        var inCodeBlock = false
        var codeLanguage: String?
        var codeLines: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !joined.isEmpty {
                blocks.append(.paragraph(text: joined))
            }
            paragraphBuffer.removeAll()
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if inCodeBlock {
                if trimmed.hasPrefix("```") {
                    let code = dedentCodeLines(codeLines).joined(separator: "\n")
                    blocks.append(.codeBlock(language: codeLanguage, code: code))
                    inCodeBlock = false
                    codeLanguage = nil
                    codeLines.removeAll()
                } else {
                    codeLines.append(rawLine)
                }
                continue
            }

            if trimmed.hasPrefix("```") {
                flushParagraph()
                inCodeBlock = true
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                codeLanguage = lang.isEmpty ? nil : lang
                codeLines.removeAll()
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(heading)
                continue
            }

            if let bullet = parseBulletItem(trimmed) {
                flushParagraph()
                blocks.append(bullet)
                continue
            }

            if let numbered = parseNumberedItem(trimmed) {
                flushParagraph()
                blocks.append(numbered)
                continue
            }

            paragraphBuffer.append(trimmed)
        }

        if inCodeBlock && !codeLines.isEmpty {
            let code = dedentCodeLines(codeLines).joined(separator: "\n")
            blocks.append(.codeBlock(language: codeLanguage, code: code))
        }
        flushParagraph()

        return blocks
    }

    /// Formats an ISO-8601 GitHub `published_at` timestamp into a short `YYYY-MM-DD` label.
    public static func formatPublishedDate(_ isoString: String?) -> String? {
        guard let raw = isoString?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let isoWithFractional = ISO8601DateFormatter()
        isoWithFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]

        guard let date = isoWithFractional.date(from: raw) ?? isoBasic.date(from: raw) else {
            return nil
        }

        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func parseHeading(_ trimmed: String) -> ReleaseNotesBlock? {
        guard trimmed.hasPrefix("#") else { return nil }
        let hashes = trimmed.prefix { $0 == "#" }
        guard hashes.count >= 1, hashes.count <= 6 else { return nil }
        let rest = trimmed.dropFirst(hashes.count)
        guard rest.first == " " else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return .heading(level: hashes.count, text: text)
    }

    private static func parseBulletItem(_ trimmed: String) -> ReleaseNotesBlock? {
        for prefix in ["- ", "* ", "• "] {
            if trimmed.hasPrefix(prefix) {
                let text = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty {
                    return .bulletItem(text: text)
                }
            }
        }
        return nil
    }

    private static func parseNumberedItem(_ trimmed: String) -> ReleaseNotesBlock? {
        let digits = trimmed.prefix { $0.isNumber }
        guard !digits.isEmpty, let number = Int(digits) else { return nil }
        let remainder = trimmed.dropFirst(digits.count)
        guard remainder.hasPrefix(". ") else { return nil }
        let text = String(remainder.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return .numberedItem(number: number, text: text)
    }

    private static func dedentCodeLines(_ lines: [String]) -> [String] {
        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !nonEmpty.isEmpty else { return [] }
        let minIndent = nonEmpty.map { line in
            line.prefix { $0 == " " || $0 == "\t" }.count
        }.min() ?? 0
        return lines.map { line in
            if line.count >= minIndent {
                return String(line.dropFirst(minIndent))
            }
            return line.trimmingCharacters(in: .whitespaces)
        }
    }
}
