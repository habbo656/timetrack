# Native SwiftUI menu bar app, macOS 27+, Apple Silicon only

The app is written in Swift with SwiftUI as a menu-bar-only app (no Dock icon while no window is open); settings, projects and reports open as windows on demand. Native code is required anyway for the on-device Apple Foundation Model (`FoundationModels`), which rules out web-based stacks. The minimum is macOS 27 rather than 26 because no macOS 26 machine is available for testing; Apple Silicon is required by the Foundation Model.

While the Report, Projects, Settings or introduction window is open or minimized, the app switches to a regular app with a Dock icon (`WindowPresenter`), and back when the last one closes. As a menu-bar-only app its windows opened behind other apps and could not be selected in Stage Manager. This deliberately relaxes story 32 of spec #5 ("no Dock icon"). The Input Line, the discard hint and the Away Time dialog do not switch it.
