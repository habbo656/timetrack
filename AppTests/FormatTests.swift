import Foundation
import Testing
import TimetrackMockData

@MainActor
struct FormatTests {
    @Test(arguments: [("38:30", 2310), ("38.5", 2310), ("38,5", 2310), ("38", 2280), (" 8:05 ", 485), ("0", 0), ("9999", 599_940)])
    func hoursAreParsed(text: String, minutes: Int) {
        #expect(Format.minutes(text) == minutes)
    }

    @Test(arguments: ["", "abc", "8:5", "8:60", ":30", "8:", "1:2:3", "-3", "10000", "10000:00", "1,2,3", "99999999999999999999"])
    func otherTextIsRefused(text: String) {
        #expect(Format.minutes(text) == nil)
    }

    @Test(arguments: [("-3:15", -195), ("−3:15", -195), ("3:15", 195), ("-0,5", -30)])
    func aBalanceMayBeNegative(text: String, minutes: Int) {
        #expect(Format.minutes(text, signed: true) == minutes)
    }

    @Test func aBalanceHasOneSign() {
        #expect(Format.minutes("--3", signed: true) == nil)
        #expect(Format.minutes("-", signed: true) == nil)
    }

    @Test(arguments: [0, 15, -195, 2310])
    func aShownBalanceCanBeTypedAgain(minutes: Int) {
        #expect(Format.minutes(Format.duration(minutes: minutes), signed: true) == minutes)
    }

    @Test func projectNames() {
        #expect(Format.projectName(MockData.demoProjects[0]) == "Acme · Acme Portal")
        #expect(Format.projectName(MockData.demoProjects[1]) == "Internal")
        #expect(Format.projectName(nil) == "No Project")
    }
}

struct WidgetLinkTests {
    @Test func linksAreReadBack() {
        for link in [WidgetLink.inputLine, .today] { #expect(WidgetLink(url: link.url) == link) }
        #expect(WidgetLink(url: URL(string: "timetrack://other")!) == nil)
        #expect(WidgetLink(url: URL(string: "https://today")!) == nil)
    }
}
