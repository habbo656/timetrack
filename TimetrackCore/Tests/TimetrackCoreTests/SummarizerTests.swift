import Foundation
import Testing
import TimetrackCore

/// Stands in for the language model (Seam B).
@MainActor
private final class FakeGenerator: SummaryGenerator {
    struct Failure: Error {}

    var availability = SummaryAvailability.available
    private(set) var requests: [SummaryRequest] = []
    /// What the model answers; asked for each request.
    var answer: (SummaryRequest) throws -> [String] = { _ in ["Generated"] }

    func waitWhilePreparing() async throws {
        while availability == .preparing { try await Task.sleep(for: .milliseconds(1)) }
    }

    func bullets(for request: SummaryRequest) async throws -> [String] {
        requests.append(request)
        return try answer(request)
    }
}

/// Generating Project Summaries (spec #5, stories 65 to 76; ticket #25).
@MainActor
struct SummarizerTests {
    static let monday = TrackingTests.monday // 2026-12-14 00:00 UTC
    let calendar = TrackingTests.utc
    let clock = TestClock(now: monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook
    let acme: Project
    private let generator = FakeGenerator()
    let summarizer: Summarizer

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        summarizer = Summarizer(book: book, generator: generator)
    }

    func at(day: Int = 0, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        Self.monday.addingTimeInterval(Double(day * 86_400 + hour * 3600 + minute * 60))
    }

    func track(_ text: String, from start: Date, to end: Date) throws {
        clock.now = start
        try book.submitInputLine(text)
        clock.now = end
        try book.stopTracking()
    }

    func summary(day: Int = 0, _ project: Project?) -> ProjectSummary? {
        book.report(days: [at(day: day)], calendar: calendar, roundingGridMinutes: 15, runningUntil: clock.now)[0]
            .projects.first { $0.project == project }?.summary
    }

    func write(_ text: String, _ project: Project?) throws {
        try book.setProjectSummary(text, day: at(), project: project, calendar: calendar)
    }

    func summarize(days: ClosedRange<Int> = 0...0) async {
        await summarizer.summarize(days: days.map { at(day: $0) }, calendar: calendar)
    }

    func waitUntilPreparing() async {
        while summarizer.phase != .preparing { await Task.yield() }
    }

    // MARK: Filling

    @Test func summarizeFillsEveryMissingSummaryInThePeriodIncludingNoProject() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        try track("Fix login @Acme", from: at(day: 1, 9), to: at(day: 1, 10))
        try track("Fix login @Acme", from: at(day: 2, 9), to: at(day: 2, 10))
        generator.answer = { _ in [" ", "- Fixed the login"] }

        await summarize(days: 0...1)

        #expect(summary(acme) == ProjectSummary(bullets: ["Fixed the login"], isEdited: false, isPlainList: false, isOutdated: false))
        #expect(summary(nil)?.bullets == ["Fixed the login"])
        #expect(summary(day: 1, acme) != nil)
        #expect(summary(day: 2, acme) == nil)
        #expect(summarizer.phase == .idle)
        #expect(summarizer.notice == nil)
    }

    /// More would describe work nobody did.
    @Test func aGeneratedSummaryHasNoMoreBulletPointsThanActivities() async throws {
        try track("Checkout API @Acme", from: at(9), to: at(11))
        try track("Review @Acme", from: at(11), to: at(12))
        generator.answer = { _ in ["Worked on the checkout API", "Reviewed code", "Performed validation and testing"] }
        await summarize()
        #expect(summary(acme)?.bullets == ["Worked on the checkout API", "Reviewed code"])
    }

    @Test func summarizeRegeneratesOutdatedSummariesAndLeavesCurrentOnes() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        await summarize()
        try track("Review @Acme", from: at(12), to: at(13))
        #expect(summary(acme)?.isOutdated == true)
        generator.answer = { _ in ["Second"] }

        await summarize()

        #expect(summary(acme)?.bullets == ["Second"])
        #expect(summary(acme)?.isOutdated == false)
        #expect(summary(nil)?.bullets == ["Generated"])
        #expect(generator.requests.count == 3)
    }

    // MARK: Edit protection

    @Test func summarizeNeverOverwritesAHandEditEvenAnOutdatedOne() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Mine", acme)
        try track("Review @Acme", from: at(12), to: at(13))
        await summarize()
        #expect(summary(acme)?.bullets == ["Mine"])
        #expect(summary(acme)?.isOutdated == true)
        #expect(generator.requests.isEmpty)
    }

    @Test func aSingleSummaryIsRegeneratedOnRequestEvenWhenEdited() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        try write("Mine", acme)
        try write("Mine too", nil)
        await summarizer.regenerate(day: at(), projectID: acme.id, calendar: calendar)
        #expect(summary(acme)?.bullets == ["Generated"])
        #expect(summary(acme)?.isEdited == false)
        #expect(summary(nil)?.bullets == ["Mine too"])
    }

    @Test func aHandEditMadeWhileGeneratingIsKept() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Mine", acme)
        generator.answer = { _ in
            try self.write("Mine, corrected", self.acme)
            return ["Generated"]
        }
        await summarizer.regenerate(day: at(), projectID: acme.id, calendar: calendar)
        #expect(summary(acme)?.bullets == ["Mine, corrected"])
    }

    @Test func aSummaryWrittenByHandWhileAnEarlierOneIsGeneratedIsKept() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        generator.answer = { _ in
            try self.write("Mine", nil)
            return ["Generated"]
        }
        await summarize()
        #expect(summary(acme)?.bullets == ["Generated"])
        #expect(summary(nil)?.bullets == ["Mine"])
    }

    @Test func timeTrackedWhileGeneratingOutdatesTheResult() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        generator.answer = { _ in
            try self.track("Review @Acme", from: self.at(12), to: self.at(13))
            return ["Generated"]
        }
        await summarize()
        #expect(summary(acme)?.bullets == ["Generated"])
        #expect(summary(acme)?.isOutdated == true)
    }

    // MARK: Prompt

    @Test func theRequestHoldsPromptLanguageAndActivitiesWithDurationsLongestFirst() async throws {
        try track("Review @Acme", from: at(9), to: at(9, 45))
        try track("Fix login @Acme", from: at(10), to: at(11))
        try track("Read mail", from: at(11), to: at(12))
        try track("Fix login @Acme", from: at(13), to: at(13, 30))
        try book.setSummaryPrompt("Be brief.")

        await summarizer.regenerate(day: at(), projectID: acme.id, calendar: calendar)
        try book.setSummaryLanguage(.german)
        await summarizer.regenerate(day: at(), projectID: acme.id, calendar: calendar)

        #expect(generator.requests == [
            SummaryRequest(instructions: "Be brief.\n\nYou MUST respond in English.",
                           prompt: "Activities:\n- Fix login (90 minutes)\n- Review (45 minutes)"),
            SummaryRequest(instructions: "Be brief.\n\nYou MUST respond in German.",
                           prompt: "Activities:\n- Fix login (90 minutes)\n- Review (45 minutes)"),
        ])
    }

    // MARK: Fallback

    @Test(arguments: [SummaryAvailability.UnavailableReason.appleIntelligenceOff, .deviceNotEligible])
    func withoutTheModelTheActivitiesAreListedWithoutDurationsAndTheReasonIsNoted(
        reason: SummaryAvailability.UnavailableReason
    ) async throws {
        try track("Review @Acme", from: at(9), to: at(9, 45))
        try track("Fix login @Acme", from: at(10), to: at(11))
        generator.availability = .unavailable(reason)
        await summarize()
        #expect(summary(acme) == ProjectSummary(bullets: ["Fix login", "Review"], isEdited: false, isPlainList: true, isOutdated: false))
        #expect(summarizer.notice == .unavailable(reason))
        #expect(generator.requests.isEmpty)
    }

    @Test func plainListsAreReplacedOnceTheModelIsAvailableUnlessEdited() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        generator.availability = .unavailable(.appleIntelligenceOff)
        await summarize()
        try write("Read a lot of mail", nil)
        generator.availability = .available
        await summarize()
        #expect(summary(acme)?.bullets == ["Generated"])
        #expect(summary(acme)?.isPlainList == false)
        #expect(summary(nil)?.bullets == ["Read a lot of mail"])
        #expect(summarizer.notice == nil)
    }

    @Test func aFailedGenerationLeavesTheSummaryAloneAndTheOthersGoOn() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        try track("Read news", from: at(day: 1, 10), to: at(day: 1, 11))
        generator.answer = { request in
            if request.prompt.contains("login") { throw FakeGenerator.Failure() }
            return request.prompt.contains("news") ? [" "] : ["Generated"]
        }
        await summarize(days: 0...1)
        #expect(summary(acme) == nil)
        #expect(summary(nil)?.bullets == ["Generated"])
        #expect(summary(day: 1, nil) == nil)
        #expect(summarizer.notice == .failed(count: 2))
    }

    // MARK: Model preparing

    @Test func generationStartsByItselfOnceTheModelIsPrepared() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        generator.availability = .preparing
        let run = Task { await summarize() }
        await waitUntilPreparing()
        #expect(summary(acme) == nil)
        generator.availability = .available
        await run.value
        #expect(summary(acme)?.bullets == ["Generated"])
        #expect(summarizer.phase == .idle)
    }

    @Test func cancellingThePreparationFallsBackToThePlainList() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        generator.availability = .preparing
        let run = Task { await summarize() }
        await waitUntilPreparing()
        summarizer.cancelPreparing()
        await run.value
        #expect(summary(acme)?.bullets == ["Fix login"])
        #expect(summary(acme)?.isPlainList == true)
        #expect(summarizer.phase == .idle)
        #expect(generator.requests.isEmpty)
    }

    @Test func whenNothingIsMissingTheModelIsNotWaitedFor() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Mine", acme)
        generator.availability = .preparing
        await summarize()
        #expect(summarizer.phase == .idle)
    }

    @Test(arguments: [true, false])
    func aHandEditMadeWhileTheModelIsPreparedIsKeptByRegenerate(cancels: Bool) async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        await summarize()
        generator.availability = .preparing
        let run = Task { await summarizer.regenerate(day: at(), projectID: acme.id, calendar: calendar) }
        await waitUntilPreparing()
        try write("Mine", acme)
        if cancels { summarizer.cancelPreparing() } else { generator.availability = .available }
        await run.value
        #expect(summary(acme)?.bullets == ["Mine"])
        #expect(summary(acme)?.isEdited == true)
    }

    @Test func whenTheModelTurnsOutUnavailableAfterWaitingTheActivitiesAreListed() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        generator.availability = .preparing
        let run = Task { await summarize() }
        await waitUntilPreparing()
        generator.availability = .unavailable(.appleIntelligenceOff)
        await run.value
        #expect(summary(acme)?.isPlainList == true)
        #expect(summarizer.notice == .unavailable(.appleIntelligenceOff))
    }

    @Test func withoutAnythingToListThereIsNoNotice() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Mine", acme)
        generator.availability = .unavailable(.appleIntelligenceOff)
        await summarize()
        #expect(summarizer.notice == nil)
    }

    @Test func withoutTheModelRegeneratingKeepsTheTextAndNotesTheReason() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Mine", acme)
        generator.availability = .unavailable(.deviceNotEligible)
        await summarizer.regenerate(day: at(), projectID: acme.id, calendar: calendar)
        #expect(summary(acme) == ProjectSummary(bullets: ["Mine"], isEdited: true, isPlainList: false, isOutdated: false))
        #expect(summarizer.notice == .kept(.deviceNotEligible))
    }

    @Test func cancellingThePreparationOfARegenerationKeepsTheText() async throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        await summarize()
        generator.availability = .preparing
        let run = Task { await summarizer.regenerate(day: at(), projectID: acme.id, calendar: calendar) }
        await waitUntilPreparing()
        summarizer.cancelPreparing()
        await run.value
        #expect(summary(acme)?.bullets == ["Generated"])
        #expect(summary(acme)?.isPlainList == false)
        #expect(summarizer.notice == nil)
    }
}
