#if os(macOS)
import AVFAudio
import Foundation

/// Reads Brian's short replies aloud with the best installed system voice (from function).
@MainActor
final class ReplySpeaker {
    private let synth = AVSpeechSynthesizer()
    private lazy var voice: AVSpeechSynthesisVoice? = {
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
    }()

    /// Speaks the first few sentences; long answers are for reading.
    func say(_ text: String) {
        let spoken = Self.spokenForm(text)
        guard !spoken.isEmpty else { return }
        stop()
        let utterance = AVSpeechUtterance(string: spoken)
        utterance.voice = voice
        utterance.rate = 0.52
        synth.speak(utterance)
    }

    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    nonisolated static func spokenForm(_ text: String, maxCharacters: Int = 320) -> String {
        // Drop fenced code blocks and markdown punctuation that sounds wrong aloud.
        var lines: [Substring] = []
        var inFence = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle(); continue }
            if !inFence { lines.append(line) }
        }
        var plain = lines.joined(separator: " ")
        for mark in ["**", "__", "`", "#"] { plain = plain.replacingOccurrences(of: mark, with: "") }
        plain = plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard plain.count > maxCharacters else { return plain }
        let head = String(plain.prefix(maxCharacters))
        if let end = head.lastIndex(where: { ".!?".contains($0) }) {
            return String(head[...end])
        }
        return head
    }
}
#endif
