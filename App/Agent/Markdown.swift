import SwiftUI

/// Absätze, Überschriften, Listen und Code. Mehr braucht der Chat nicht.
struct Markdown: View {
    let text: String
    private enum Block: Hashable { case text(String), heading(String), bullet(String, Int), number(String, String, Int), code(String) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(Self.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let line): styled(line)
                case .heading(let line): styled(line).fontWeight(.semibold).padding(.top, 4)
                case .bullet(let line, let level): item("•", line, level)
                case .number(let number, let line, let level): item(number, line, level)
                case .code(let code):
                    Text(code).font(.system(size: 12.5, design: .monospaced)).textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func item(_ mark: String, _ line: String, _ level: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(mark).font(.system(size: 14.5)).foregroundStyle(.secondary).frame(minWidth: 12, alignment: .trailing)
            styled(line)
        }
        .padding(.leading, CGFloat(level) * 18)
    }
    private func styled(_ line: String) -> some View {
        Text((try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(line))
            .tint(.secondary).font(.system(size: 14.5)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    private static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = [], code: [String]?
        for raw in text.components(separatedBy: "\n") {
            if raw.hasPrefix("```") { if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))); code = nil } else { code = [] }; continue }
            if code != nil { code?.append(raw); continue }
            let line = raw.trimmingCharacters(in: .whitespaces), level = min(3, raw.prefix { $0 == " " }.count / 2)
            if line.isEmpty { continue }
            if let m = line.firstMatch(of: /^#{1,4} (.+)$/) { blocks.append(.heading(String(m.1))) }
            else if let m = line.firstMatch(of: /^[-*•] (.+)$/) { blocks.append(.bullet(String(m.1), level)) }
            else if let m = line.firstMatch(of: /^(\d+[.)]) (.+)$/) { blocks.append(.number(String(m.1), String(m.2), level)) }
            else { blocks.append(.text(line)) }
        }
        if let code { blocks.append(.code(code.joined(separator: "\n"))) }
        return blocks
    }
}
