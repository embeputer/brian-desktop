import Foundation

/// Autocomplete for a composer that starts with `/`.
public enum SlashSuggestions {
    /// Commands whose name starts with, then contains, what follows the slash.
    /// Returns nothing once the text has a space (the command is already chosen).
    public static func matches(for text: String, in commands: [SlashCommand], limit: Int = 6) -> [SlashCommand] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/"), !trimmed.contains(" "), !text.hasSuffix(" ") else { return [] }
        let query = String(trimmed.dropFirst()).lowercased()
        if query.isEmpty { return Array(commands.prefix(limit)) }
        let prefix = commands.filter { $0.name.lowercased().hasPrefix(query) }
        let rest = commands.filter {
            let name = $0.name.lowercased()
            return !name.hasPrefix(query) && name.contains(query)
        }
        return Array((prefix + rest).prefix(limit))
    }
}
