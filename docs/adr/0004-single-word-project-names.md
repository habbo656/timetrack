# Single-word Project names with an optional description

A Project's name is a single word, the handle written as `@Name` in the input line; an optional longer description (e.g. "Acme Portal" for `@Acme`) is shown next to the name wherever the Project appears (Report, menu, tooltip, input line suggestions, export) but is never matched by `@`. The input line then parses `@` as exactly one word, which keeps the syntax unambiguous while typing and lets autocomplete work word by word. Matching the longest known multi-word name after `@` and quoting multi-word names (`@"Acme Portal"`) were considered and rejected: the first is ambiguous while a name is still being typed, the second is awkward to type.

## Consequences

Project management (#13, #15) must reject names containing whitespace and offer the description field. The display format is "Name · Description", or the name alone without a description.
