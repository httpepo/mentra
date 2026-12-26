import Foundation

enum EventNotes {
    static func readable(_ notes: String?, without meeting: MeetingLink?) -> String? {
        guard var text = notes else { return nil }
        text.replace(#/-::~[:~]*::-[\s\S]*?(?:-::~[:~]*::-|\z)/#, with: "\n")
        text = text.replacing(#/_{20,}[\s\S]*?(?:_{20,}|\z)/#) { block in
            block.output.contains("Microsoft Teams") || block.output.contains("teams.microsoft.com") ? "\n" : String(block.output)
        }
        text.replace(#/<\s*(?:br|\/p|\/div|\/li)\s*\/?\s*>/#.ignoresCase(), with: "\n")
        text.replace(#/<\/?[A-Za-z][^<>\n]*>/#, with: "")
        for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            text.replace(entity, with: character)
        }
        if let meeting { text.replace(meeting.url.absoluteString, with: "") }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
