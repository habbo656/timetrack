# An own small template language for the Markdown export

"Copy" writes the Report through a template the user can edit (#26). The user chose one template with loops and conditions over a fixed format and over two flat texts with placeholders (one per Day, one per Project), so that everything, including whether single Activities appear, is theirs to decide.

The language is a subset of Mustache, implemented in `TimetrackCore` (`ExportTemplate.swift`): variables, sections and inverted sections. A Mustache package was rejected: it would be a second third-party dependency for about 150 lines, and Mustache renders an unknown name as nothing, while here a typo is an error with its line. Two more differences serve Markdown: `|` is escaped in inserted texts on lines that start with `|`, and runs of blank lines shrink to one.

## Consequences

Users' templates are stored, so variable names (English, listed in Settings) and the syntax must stay compatible: add names, do not rename them. A faulty template is stored as typed, but "Copy" refuses it with a notice instead of copying something incomplete.
