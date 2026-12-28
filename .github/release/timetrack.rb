# Generated from .github/release/timetrack.rb in habbo656/timetrack at each release. Change it there.
cask "timetrack" do
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/habbo656/timetrack/releases/download/v#{version}/Timetrack-#{version}.dmg"
  name "Timetrack"
  desc "Menu bar time tracker with a report per project and day"
  homepage "https://github.com/habbo656/timetrack"

  depends_on arch: :arm64
  depends_on macos: :golden_gate

  app "Timetrack.app"

  uninstall quit: "de.habbo656.timetrack"

  # Without Full Disk Access for the terminal, macOS protects a container's folder itself, but not the `Data` in it.
  zap trash: [
    "~/Library/Application Scripts/de.habbo656.timetrack",
    "~/Library/Application Scripts/de.habbo656.timetrack.widgets",
    "~/Library/Application Support/Timetrack Widgets",
    "~/Library/Application Support/Timetrack",
    "~/Library/Containers/de.habbo656.timetrack",
    "~/Library/Containers/de.habbo656.timetrack.widgets",
    "~/Library/Containers/de.habbo656.timetrack.widgets/Data",
    "~/Library/Containers/de.habbo656.timetrack/Data",
  ]

  caveats <<~EOS
    Timetrack is not notarized by Apple, so macOS blocks each new version, also
    after an upgrade, until you allow it once: open Timetrack, click "Done", then
    choose System Settings > Privacy & Security > Open Anyway. Details:
      https://github.com/habbo656/timetrack#allowing-the-app-in-macos

    `brew uninstall --zap` also moves all your tracked time to the Trash.
    Before uninstalling, turn off "Launch at login" in Timetrack's settings.
  EOS
end
