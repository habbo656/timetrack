import Foundation
import Testing
@testable import TimetrackCore

/// An Ollama that can come and go.
private final class FakeOllama: OllamaConnection, @unchecked Sendable {
    private let lock = NSLock()
    private var current = SimulatedOllama.State.reachable
    private var received: [URL] = []

    var state: SimulatedOllama.State {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
    var requests: [URL] { lock.withLock { received } }

    func answer(to request: URLRequest) async throws -> (status: Int, body: Data) {
        let state = lock.withLock {
            received.append(request.url!)
            return current
        }
        return try await SimulatedOllama(state: state).answer(to: request)
    }
}

/// Choosing the language model in Settings (ticket #161).
@MainActor
struct LanguageModelSettingsTests {
    private let ollama = FakeOllama()
    let store: AppStore
    let book: ProjectBook
    var settings: LanguageModelSettings { store.languageModel }

    init() throws {
        book = try ProjectBook(inMemory: true, clock: { LaunchOptions.now })
        store = AppStore(projectBook: book, summaryGenerator: SimulatedGenerator(state: .available), ollama: ollama,
                         calendarProvider: SimulatedCalendar(events: []))
    }

    func enter(_ address: String) async {
        settings.addressText = address
        settings.commitAddress()
        await settings.refreshed()
    }

    func selectOllama() async {
        settings.source = .ollama
        await settings.refreshed()
    }

    @Test func ollamaIsNotContactedBeforeItIsSelected() async {
        #expect(settings.source == .appleIntelligence)
        settings.refresh()
        await settings.refreshed()
        #expect(ollama.requests.isEmpty)

        await selectOllama()
        #expect(settings.models?.map(\.name) == [SimulatedOllama.localModel, SimulatedOllama.cloudModel])
        #expect(settings.problem == nil)
        #expect(settings.model == nil)
        #expect(book.languageModelSource == .ollama)
    }

    @Test func whileTheModelIsTurnedOffOllamaIsNotContacted() async {
        store.summarizesWithModel = false
        await selectOllama()
        #expect(ollama.requests.isEmpty)
        store.summarizesWithModel = true
        await settings.refreshed()
        #expect(settings.models?.count == 2)
    }

    @Test func aProblemIsShownUntilOllamaAnswers() async {
        ollama.state = .unreachable
        await selectOllama()
        #expect(settings.problem == .notReachable)
        #expect(settings.models == nil)
        ollama.state = .noModels
        settings.refresh()
        await settings.refreshed()
        #expect(settings.problem == nil)
        #expect(settings.models == [])
    }

    @Test func aNewAddressIsStoredCompletedAndAsked() async {
        await selectOllama()
        await enter("192.168.1.5")
        #expect(settings.addressText == "http://192.168.1.5:11434")
        #expect(book.ollamaAddress.text == "http://192.168.1.5:11434")
        #expect(ollama.requests.last?.host() == "192.168.1.5")
        #expect(!settings.isAddressInvalid)
        #expect(settings.remoteHost == "192.168.1.5")
        await enter("localhost")
        #expect(settings.remoteHost == nil)
    }

    @Test func anInvalidAddressIsReportedAndNotUsed() async {
        await selectOllama()
        let requests = ollama.requests.count
        await enter("http://local host")
        #expect(settings.isAddressInvalid)
        #expect(settings.addressText == "http://local host")
        #expect(book.ollamaAddress == .default)
        #expect(ollama.requests.count == requests)
        settings.addressText = "http://localhost"
        #expect(!settings.isAddressInvalid)
    }

    @Test func theWarningStaysWhileAnInvalidAddressLeavesTheRemoteOneInUse() async {
        await selectOllama()
        await enter("192.168.1.5")
        await enter("http://local host")
        #expect(settings.isAddressInvalid)
        #expect(settings.remoteHost == "192.168.1.5")
    }

    @Test func quittingStoresTheAddressWithoutContactingIt() async {
        await selectOllama()
        let requests = ollama.requests.count
        settings.addressText = "http://local host"
        #expect(!settings.storeAddress())
        settings.addressText = "192.168.1.5"
        #expect(settings.storeAddress())
        await settings.refreshed()
        #expect(book.ollamaAddress.host == "192.168.1.5")
        #expect(ollama.requests.count == requests)
    }

    @Test func selectingACloudModelWarns() async {
        await selectOllama()
        settings.model = SimulatedOllama.localModel
        #expect(!settings.sendsToCloud)
        settings.model = SimulatedOllama.cloudModel
        #expect(settings.sendsToCloud)
        #expect(book.ollamaModel == SimulatedOllama.cloudModel)
        settings.source = .appleIntelligence
        #expect(!settings.sendsToCloud)
    }

    @Test func aChoiceThatCannotBeStoredIsTakenBack() async {
        await selectOllama()
        var failures = 0
        store.onSaveFailure = { _ in failures += 1 }
        book.simulatedSaveFailure = DiskFull()
        settings.source = .appleIntelligence
        settings.model = SimulatedOllama.localModel
        settings.addressText = "example.com"
        settings.commitAddress()
        book.simulatedSaveFailure = nil
        #expect(failures == 3)
        #expect(settings.source == .ollama)
        #expect(settings.model == nil)
        // The text stays, to try again.
        #expect(settings.addressText == "example.com")
        #expect(book.ollamaAddress == .default)
    }
}
