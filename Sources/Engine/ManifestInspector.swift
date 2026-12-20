import Foundation

struct ManifestReport {
    let kind: String
    let drmIndicators: [String]
    let keyIDs: [String]
    let keyReferences: [String]
    let notes: [String]
}

enum ManifestInspector {
    static func inspect(url: URL, text: String) -> ManifestReport {
        let lower = text.lowercased()
        var systems: [String] = []
        var kids: [String] = []
        var refs: [String] = []
        var notes: [String] = []

        func add(_ value: String, to array: inout [String]) {
            if !array.contains(value) { array.append(value) }
        }

        if lower.contains("skd://") || lower.contains("com.apple.streamingkeydelivery") {
            add("FairPlay Streaming", to: &systems)
        }
        if lower.contains("edef8ba9-79d6-4ace-a3c8-27dcd51d21ed") || lower.contains("widevine") {
            add("Widevine", to: &systems)
        }
        if lower.contains("9a04f079-9840-4286-ab92-e65be0885f95") || lower.contains("playready") {
            add("PlayReady", to: &systems)
        }
        if lower.contains("e2719d58-a985-b3c9-781a-b030af78d30e") || lower.contains("clearkey") {
            add("ClearKey indicator", to: &systems)
        }
        if lower.contains("aes-128") { add("HLS AES-128", to: &systems) }
        if lower.contains("sample-aes") { add("HLS SAMPLE-AES", to: &systems) }
        if lower.contains("cenc") { add("CENC", to: &systems) }

        let patterns = [
            #"(?i)\bdefault_kid\s*=\s*"?([0-9a-f]{8}-[0-9a-f-]{27,})"#,
            #"(?i)\bdefault_kid\s*=\s*"?([0-9a-f]{32})"#,
            #"(?i)<(?:cenc:)?default_kid[^>]*>([0-9a-fA-F-]{32,36})</"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = text as NSString
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges > 1 {
                add(ns.substring(with: match.range(at: 1)).lowercased(), to: &kids)
            }
        }

        let lines = text.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#EXT-X-KEY") {
                if let range = trimmed.range(of: #"URI="([^"]+)""#, options: .regularExpression) {
                    let raw = String(trimmed[range]).dropFirst(5).dropFirst().dropLast()
                    add(String(raw), to: &refs)
                }
            }
            if trimmed.lowercased().contains("<cenc:pssh") {
                notes.append("CENC PSSH box present; payload not decoded or exported.")
            }
        }

        if systems.isEmpty { notes.append("No recognised DRM marker found in the retrieved text. This is not proof that the media is unprotected.") }
        if !kids.isEmpty { notes.append("KIDs are identifiers only; this app does not extract or export content keys.") }
        if !refs.isEmpty { notes.append("HLS key URI references found. URI values may be provider-specific.") }

        let kind = text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U") ? "HLS" : "DASH / XML"
        return ManifestReport(kind: kind, drmIndicators: systems, keyIDs: kids, keyReferences: refs, notes: notes)
    }
}
