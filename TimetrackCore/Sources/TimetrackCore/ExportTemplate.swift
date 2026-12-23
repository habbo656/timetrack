import Foundation

/// Why an Export Template cannot be used.
public struct ExportTemplateError: Error, Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// `{{` without `}}` on the same line.
        case unclosedTag
        /// No such variable, or not at this place.
        case unknownName(String)
        /// A list or flag inserted like a text.
        case needsSection(String)
        /// `{{#name}}` without `{{/name}}`.
        case unclosedSection(String)
        /// `{{/name}}` that does not close the section opened last.
        case unexpectedEnd(String)
    }

    /// Counted from 1.
    public let line: Int
    public let reason: Reason

    public init(line: Int, reason: Reason) {
        self.line = line
        self.reason = reason
    }
}

/// The template language of the Markdown export, a small subset of Mustache (docs/adr/0008): `{{name}}` inserts a
/// variable; `{{#name}}…{{/name}}` repeats its content for each item of a list, or shows it when a flag is on or a text
/// is not empty; `{{^name}}…{{/name}}` shows it when the list or text is empty or the flag is off. Inside a section,
/// the surrounding variables stay usable. A line with nothing but section tags leaves no line behind;
/// in a Markdown table row, inserted texts have their `|` escaped.
struct ExportTemplate {
    /// What a name stands for; an item of a list has variables of its own.
    indirect enum Variable {
        case text, flag
        case list([String: Variable])
    }

    enum Value {
        case text(String)
        case flag(Bool)
        case list([[String: Value]])
    }

    private indirect enum Node {
        case text(String)
        case variable(String, escapesPipes: Bool)
        case section(String, isInverted: Bool, [Node])
    }

    private enum Token {
        case text(String)
        case variable(String)
        case open(String, isInverted: Bool)
        case close(String)

        var isSectionTag: Bool {
            switch self {
            case .open, .close: true
            case .text, .variable: false
            }
        }
    }

    private let nodes: [Node]

    /// Checks the whole template against the `variables` that will be rendered into it.
    init(_ template: String, variables: [String: Variable]) throws(ExportTemplateError) {
        struct Section {
            var name = ""
            var isInverted = false
            var line = 1
            var variables: [String: Variable]
            var nodes: [Node] = []
        }
        /// The sections open at this point, the template itself first.
        var open = [Section(variables: variables)]

        let lines = template.replacing("\r\n", with: "\n").components(separatedBy: .newlines)
        for (index, text) in lines.enumerated() {
            let line = index + 1
            func variable(_ name: String) throws(ExportTemplateError) -> Variable {
                guard let variable = open.last(where: { $0.variables[name] != nil })?.variables[name] else {
                    throw ExportTemplateError(line: line, reason: .unknownName(name))
                }
                return variable
            }
            guard let tokens = Self.tokens(in: text, isLast: line == lines.count) else {
                throw ExportTemplateError(line: line, reason: .unclosedTag)
            }
            let isTableRow = Self.isTableRow(tokens)
            for token in tokens {
                switch token {
                case let .text(text): open[open.count - 1].nodes.append(.text(text))
                case let .variable(name):
                    guard case .text = try variable(name) else {
                        throw ExportTemplateError(line: line, reason: .needsSection(name))
                    }
                    open[open.count - 1].nodes.append(.variable(name, escapesPipes: isTableRow))
                case let .open(name, isInverted):
                    var section = Section(name: name, isInverted: isInverted, line: line, variables: [:])
                    // An inverted section shows an empty list: there is no item whose variables it could use.
                    if case let .list(item) = try variable(name), !isInverted { section.variables = item }
                    open.append(section)
                case let .close(name):
                    guard open.count > 1, let section = open.last, section.name == name else {
                        throw ExportTemplateError(line: line, reason: .unexpectedEnd(name))
                    }
                    open.removeLast()
                    open[open.count - 1].nodes.append(.section(name, isInverted: section.isInverted, section.nodes))
                }
            }
        }
        if open.count > 1, let section = open.last {
            throw ExportTemplateError(line: section.line, reason: .unclosedSection(section.name))
        }
        nodes = open[0].nodes
    }

    func render(_ values: [String: Value]) -> String {
        Self.render(nodes, in: [values])
    }

    /// `scopes`: the innermost last.
    private static func render(_ nodes: [Node], in scopes: [[String: Value]]) -> String {
        func value(_ name: String) -> Value? { scopes.last { $0[name] != nil }?[name] }
        return nodes.map { node in
            switch node {
            case let .text(text): return text
            case let .variable(name, escapesPipes):
                guard case let .text(text) = value(name) else { return "" }
                return escapesPipes ? text.replacing("|", with: "\\|") : text
            case let .section(name, isInverted, content):
                let items: [[String: Value]] = switch value(name) {
                case let .list(items): items
                case let .flag(isOn): isOn ? [[:]] : []
                case let .text(text): text.isEmpty ? [] : [[:]]
                case nil: []
                }
                if isInverted { return items.isEmpty ? render(content, in: scopes) : "" }
                return items.map { render(content, in: scopes + [$0]) }.joined()
            }
        }
        .joined()
    }

    /// Whether the line's own text, after any section tags, starts with `|`.
    private static func isTableRow(_ tokens: [Token]) -> Bool {
        for token in tokens where !token.isSectionTag {
            guard case let .text(text) = token else { return false }
            let start = text.drop(while: \.isWhitespace)
            if !start.isEmpty { return start.hasPrefix("|") }
        }
        return false
    }

    /// `nil`: a tag is not closed on this line.
    private static func tokens(in line: String, isLast: Bool) -> [Token]? {
        var tokens: [Token] = []
        var rest = line[...]
        while let start = rest.range(of: "{{") {
            guard let end = rest[start.upperBound...].range(of: "}}") else { return nil }
            if start.lowerBound > rest.startIndex { tokens.append(.text(String(rest[..<start.lowerBound]))) }
            let tag = rest[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespaces)
            let name = tag.dropFirst().trimmingCharacters(in: .whitespaces)
            let token: Token = switch tag.first {
            case "#": .open(name, isInverted: false)
            case "^": .open(name, isInverted: true)
            case "/": .close(name)
            default: .variable(tag)
            }
            tokens.append(token)
            rest = rest[end.upperBound...]
        }
        if !rest.isEmpty { tokens.append(.text(String(rest))) }

        let hasOnlySectionTags = tokens.contains(where: \.isSectionTag) && tokens.allSatisfy { token in
            if case let .text(text) = token { return text.allSatisfy(\.isWhitespace) }
            return token.isSectionTag
        }
        if hasOnlySectionTags { return tokens.filter(\.isSectionTag) }
        return isLast ? tokens : tokens + [.text("\n")]
    }
}
