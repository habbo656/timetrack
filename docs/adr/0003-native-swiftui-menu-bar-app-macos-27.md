# Native SwiftUI menu bar app, macOS 27+, Apple Silicon only

The app is written in Swift with SwiftUI as a menu-bar-only app (no Dock icon); settings, projects and reports open as windows on demand. Native code is required anyway for the on-device Apple Foundation Model (`FoundationModels`), which rules out web-based stacks. The minimum is macOS 27 rather than 26 because no macOS 26 machine is available for testing; Apple Silicon is required by the Foundation Model.
