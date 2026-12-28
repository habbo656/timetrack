import Foundation

/// Completing the `@` word of a Project while an Activity is typed, in the Input Line and in the text fields of editors.
extension ProjectDirectory {
    /// Non-archived Projects whose name starts with the `@` word at the end of `text` (the word being typed),
    /// by name. Empty when the text does not end in an `@` word, or when it already names the only match.
    public func projectCompletions(for text: String) -> [ProjectValue] {
        projectCompletions(for: text, at: text.endIndex)
    }

    /// The same for the `@` word that `cursor` is in or right after, anywhere in `text`.
    public func projectCompletions(for text: String, at cursor: String.Index) -> [ProjectValue] {
        let word = text[wordRange(in: text, at: cursor)]
        // In front of the `@`, something else is being typed.
        guard word.hasPrefix("@"), cursor > word.startIndex else { return [] }
        let name = word.dropFirst()
        let matches = projects
            .filter { !$0.isArchived && $0.name.lowercased().hasPrefix(name.lowercased()) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if matches.count == 1, matches[0].name.caseInsensitiveCompare(name) == .orderedSame { return [] }
        return matches
    }

    /// `text` with the `@` word being typed replaced by `@Name ` of `project`.
    public func completingProject(_ project: ProjectValue, in text: String) -> String {
        text[..<wordRange(in: text, at: text.endIndex).lowerBound] + "@\(project.name) "
    }

    /// `text` with the `@` word at `cursor` replaced by `@Name` of `project`, and the cursor right after it. Other words
    /// naming a Project disappear, since an Activity has only one; archived ones too, which stay valid while editing.
    /// Adds no space, unlike the Input Line's completion at the end of the text: here the rest of the text may follow.
    public func completingProject(_ project: ProjectValue, in text: String, at cursor: String.Index) -> (text: String, cursor: String.Index) {
        let word = wordRange(in: text, at: cursor)
        let before = removingProjects(from: text[..<word.lowerBound])
        var after = removingProjects(from: text[word.upperBound...])
        // A Project removed at the end leaves the whitespace in front of it.
        if after.last?.isWhitespace == true, text.last?.isWhitespace == false {
            after = String(after.reversed().drop(while: \.isWhitespace).reversed())
        }
        let completed = before + "@\(project.name)"
        // An index into `completed` is not guaranteed to be valid in the longer text.
        let text = completed + after
        return (text, String.Index(utf16Offset: completed.utf16.count, in: text))
    }

    /// `text` without the `@` words naming a Project, each with the whitespace that follows it.
    private func removingProjects(from text: Substring) -> String {
        var result = "", rest = text
        while let first = rest.first {
            let isSpace = first.isWhitespace
            let run = rest.prefix { $0.isWhitespace == isSpace }
            rest = rest[run.endIndex...]
            if !isSpace, run.hasPrefix("@"), projects.contains(where: { $0.name.caseInsensitiveCompare(run.dropFirst()) == .orderedSame }) {
                rest = rest.drop(while: \.isWhitespace)
            } else {
                result += run
            }
        }
        return result
    }

    /// The characters around `cursor` up to the next whitespace on both sides; empty between whitespace.
    private func wordRange(in text: String, at cursor: String.Index) -> Range<String.Index> {
        let start = text[..<cursor].lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        let end = text[cursor...].firstIndex(where: \.isWhitespace) ?? text.endIndex
        return start..<end
    }
}
