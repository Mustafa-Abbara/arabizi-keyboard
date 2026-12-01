#if os(Windows)
import Foundation
import Testing
import WinSDK
@testable import HarfiCoreC

// The keyboard's link to harfi-engine at its real interface, the named pipe (docs/FAILURE_MATRIX.md): a stand-in
// engine on a pipe of its own takes the request and then misbehaves. Whatever it does, the client gives up within the
// deadline plus its margin and returns nil, so the keyboard converts with its own rules (the person sees Arabic and
// can fix it); it never hangs the app and never takes a broken reply for an answer.

private let repo = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../..").standardized

/// A folder that looks installed to the client: the config, and a harfi-engine.exe it would start (never run here,
/// since the stand-in's pipe is always there first).
private func installedFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "harfi-client-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder.appending(path: "config"), withIntermediateDirectories: true)
    for name in ["engine.json", "models.json"] {
        try FileManager.default.copyItem(at: repo.appending(path: "config/\(name)"),
                                         to: folder.appending(path: "config/\(name)"))
    }
    try Data().write(to: folder.appending(path: "harfi-engine.exe"))
    return folder
}

/// A stand-in engine: for each behaviour in turn, one connection, one request read, then the behaviour with the pipe
/// and the request's id (the client opens a new connection for every request).
private final class StandInEngine: @unchecked Sendable {
    let name = #"\\.\pipe\harfi-test-"# + UUID().uuidString
    private let ready = DispatchSemaphore(value: 0)
    private let finished = DispatchSemaphore(value: 0)

    convenience init(_ behave: @escaping @Sendable (HANDLE, String) -> Void) { self.init([behave]) }

    init(_ behaviours: [@Sendable (HANDLE, String) -> Void]) {
        Thread.detachNewThread { [name, ready, finished] in
            for (n, behave) in behaviours.enumerated() {
                let pipe = name.withCString(encodedAs: UTF16.self) {
                    CreateNamedPipeW($0, DWORD(PIPE_ACCESS_DUPLEX),
                                     DWORD(PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT), 1, 65_536, 65_536, 0, nil)
                }
                if n == 0 { ready.signal() }
                guard let pipe, pipe != HANDLE(bitPattern: -1) else { break }
                if ConnectNamedPipe(pipe, nil) || GetLastError() == DWORD(ERROR_PIPE_CONNECTED) {
                    var buffer = [UInt8](repeating: 0, count: 65_536)
                    var read: DWORD = 0
                    _ = ReadFile(pipe, &buffer, DWORD(buffer.count), &read, nil)  // the request
                    let request = try? JSONSerialization.jsonObject(with: Data(buffer[..<Int(read)])) as? [String: Any]
                    behave(pipe, request?["id"] as? String ?? "")
                }
                CloseHandle(pipe)
            }
            finished.signal()
        }
        ready.wait()
    }

    private let lock = NSLock()
    private var done = false

    /// Waits for the stand-in to finish (it may still be sleeping after the client gave up); later calls return.
    func wait() {
        guard lock.withLock({ !done }) else { return }
        _ = finished.wait(timeout: .now() + 10)
        lock.withLock { done = true }
    }
}

/// A well-formed answer line for request `id` (a real engine echoes the request's id).
private func answer(_ text: String, _ outcome: String = "model", id: String) -> String {
    #"{"v":1,"id":"\#(id)","text":"\#(text)","outcome":"\#(outcome)","latencyMs":5}"# + "\n"
}

private func reply(_ text: String, on pipe: HANDLE) {
    var bytes = Array(text.utf8)
    var written: DWORD = 0
    _ = WriteFile(pipe, &bytes, DWORD(bytes.count), &written, nil)
    FlushFileBuffers(pipe)
}

/// The client's answer to a short message against `engine`, and how long it took.
private func ask(_ engine: StandInEngine) throws -> (text: String?, seconds: Double) {
    let client = try #require(EngineClient(folder: try installedFolder(), pipeName: engine.name))
    let started = Date()
    let text = client.convert("kifak")
    return (text, Date().timeIntervalSince(started))
}

/// The most the client may wait for "kifak": its deadline (config/engine.json) plus the reply margin, plus slack.
private let patience = 1.5 + Double(EngineClient.replyMarginMs) / 1000 + 0.5

@Test func aWellBehavedEngineIsAnswered() throws {
    let engine = StandInEngine { pipe, id in reply(answer("كيفك", id: id), on: pipe) }
    defer { engine.wait() }
    #expect(try ask(engine).text == "كيفك")  // the stand-in works: the cases below fail for their own reasons
}

/// An answer that carries another request's id is never taken for this one's: the keyboard uses its rules, and the
/// next request, answered with its own id, gets the engine's text (found by Omar's review, 1 Dec 2026).
@Test func anAnswerToAnotherRequestIsNotTakenAndTheNextOneWorks() throws {
    let engine = StandInEngine([
        { pipe, _ in reply(answer("كيفك", id: UUID().uuidString), on: pipe) },
        { pipe, id in reply(answer("كيفك", id: id), on: pipe) },
    ])
    defer { engine.wait() }
    let client = try #require(EngineClient(folder: try installedFolder(), pipeName: engine.name))
    #expect(client.convert("kifak") == nil)
    #expect(client.convert("kifak") == "كيفك")
}

@Test func anEngineThatDiesMidRequestGivesTheRulesAtOnce() throws {
    let engine = StandInEngine { _, _ in }  // reads the request, then its pipe is closed: a crash
    defer { engine.wait() }
    let (text, seconds) = try ask(engine)
    #expect(text == nil)
    #expect(seconds < 1)  // a broken pipe is seen at once, not after the deadline
}

@Test(arguments: ["not json at all\n", "{\"v\":1,\"text\":\n", "\n"])
func aMalformedReplyIsNeverTakenForAnAnswer(line: String) throws {
    let engine = StandInEngine { pipe, _ in reply(line, on: pipe) }
    defer { engine.wait() }
    let (text, seconds) = try ask(engine)
    #expect(text == nil && seconds < patience)
}

@Test func halfAReplyAndAHangUpGivesTheRules() throws {
    let engine = StandInEngine { pipe, id in reply(#"{"v":1,"id":"\#(id)"#, on: pipe) }
    defer { engine.wait() }
    let (text, seconds) = try ask(engine)
    #expect(text == nil && seconds < patience)
}

@Test func aSilentEngineIsGivenUpAfterTheDeadline() throws {
    let engine = StandInEngine { _, _ in Thread.sleep(forTimeInterval: patience + 1) }  // alive, never answers
    defer { engine.wait() }
    let (text, seconds) = try ask(engine)
    #expect(text == nil)
    #expect(seconds >= 1.5 && seconds < patience)  // waited for the deadline, then let the keyboard type
}
// Stale state: the live preview converts ahead and Enter takes a ready conversion instead of asking again. A ready
// conversion is used only for exactly the text it was made for, and a rule fallback is never kept as one.

private func eventually(_ seconds: Double = 3, _ condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.02)
    }
    return condition()
}

@Test func aPreviewIsUsedOnlyForTheTextItWasMadeFor() throws {
    let engine = StandInEngine { pipe, id in reply(answer("كيفك", id: id), on: pipe) }
    defer { engine.wait() }
    let client = try #require(EngineClient(folder: try installedFolder(), pipeName: engine.name))
    let previews = PreviewConversions(engine: client)
    #expect(previews.request("kifak"))
    #expect(eventually { previews.arabic(for: "kifak") == "كيفك" })
    #expect(previews.arabic(for: "kifak ya") == nil)  // typed on since: never the old conversion
    #expect(previews.arabic(for: "kifa") == nil)  // or a letter deleted
}

@Test func aRuleFallbackIsNeverKeptForEnter() throws {
    let engine = StandInEngine { pipe, id in reply(answer("كيفاك", "fallbackTimeout", id: id), on: pipe) }
    defer { engine.wait() }
    let client = try #require(EngineClient(folder: try installedFolder(), pipeName: engine.name))
    let previews = PreviewConversions(engine: client)
    #expect(previews.request("kifak"))
    engine.wait()  // the stand-in has answered
    Thread.sleep(forTimeInterval: 0.2)
    #expect(previews.arabic(for: "kifak") == nil)  // Enter asks the engine again instead of sending the fallback
}
#endif
