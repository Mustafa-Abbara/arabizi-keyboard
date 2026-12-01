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

/// A stand-in engine: one pipe instance, one request read, then `behave` with the pipe.
private final class StandInEngine: @unchecked Sendable {
    let name = #"\\.\pipe\harfi-test-"# + UUID().uuidString
    private let ready = DispatchSemaphore(value: 0)
    private let finished = DispatchSemaphore(value: 0)

    init(_ behave: @escaping @Sendable (HANDLE) -> Void) {
        Thread.detachNewThread { [name, ready, finished] in
            let pipe = name.withCString(encodedAs: UTF16.self) {
                CreateNamedPipeW($0, DWORD(PIPE_ACCESS_DUPLEX), DWORD(PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT),
                                 1, 65_536, 65_536, 0, nil)
            }
            ready.signal()
            guard let pipe, pipe != HANDLE(bitPattern: -1) else { finished.signal(); return }
            if ConnectNamedPipe(pipe, nil) || GetLastError() == DWORD(ERROR_PIPE_CONNECTED) {
                var buffer = [UInt8](repeating: 0, count: 65_536)
                var read: DWORD = 0
                _ = ReadFile(pipe, &buffer, DWORD(buffer.count), &read, nil)  // the request
                behave(pipe)
            }
            CloseHandle(pipe)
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
    let engine = StandInEngine { pipe in
        reply(#"{"v":1,"id":"00000000-0000-0000-0000-000000000001","text":"كيفك","outcome":"model","latencyMs":5}"# + "\n",
              on: pipe)
    }
    defer { engine.wait() }
    #expect(try ask(engine).text == "كيفك")  // the stand-in works: the cases below fail for their own reasons
}

@Test func anEngineThatDiesMidRequestGivesTheRulesAtOnce() throws {
    let engine = StandInEngine { _ in }  // reads the request, then its pipe is closed: a crash
    defer { engine.wait() }
    let (text, seconds) = try ask(engine)
    #expect(text == nil)
    #expect(seconds < 1)  // a broken pipe is seen at once, not after the deadline
}

@Test(arguments: ["not json at all\n", "{\"v\":1,\"text\":\n", "\n"])
func aMalformedReplyIsNeverTakenForAnAnswer(line: String) throws {
    let engine = StandInEngine { pipe in reply(line, on: pipe) }
    defer { engine.wait() }
    let (text, seconds) = try ask(engine)
    #expect(text == nil && seconds < patience)
}

@Test func halfAReplyAndAHangUpGivesTheRules() throws {
    let engine = StandInEngine { pipe in reply(#"{"v":1,"id":"00000000-0000-0000-0000-0000"#, on: pipe) }
    defer { engine.wait() }
    let (text, seconds) = try ask(engine)
    #expect(text == nil && seconds < patience)
}

@Test func aSilentEngineIsGivenUpAfterTheDeadline() throws {
    let engine = StandInEngine { _ in Thread.sleep(forTimeInterval: patience + 1) }  // alive, never answers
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
    let engine = StandInEngine { pipe in
        reply(#"{"v":1,"id":"00000000-0000-0000-0000-000000000001","text":"كيفك","outcome":"model","latencyMs":5}"# + "\n",
              on: pipe)
    }
    defer { engine.wait() }
    let client = try #require(EngineClient(folder: try installedFolder(), pipeName: engine.name))
    let previews = PreviewConversions(engine: client)
    #expect(previews.request("kifak"))
    #expect(eventually { previews.arabic(for: "kifak") == "كيفك" })
    #expect(previews.arabic(for: "kifak ya") == nil)  // typed on since: never the old conversion
    #expect(previews.arabic(for: "kifa") == nil)  // or a letter deleted
}

@Test func aRuleFallbackIsNeverKeptForEnter() throws {
    let engine = StandInEngine { pipe in
        reply(#"{"v":1,"id":"00000000-0000-0000-0000-000000000001","text":"كيفاك","outcome":"fallbackTimeout","latencyMs":1500}"#
              + "\n", on: pipe)
    }
    defer { engine.wait() }
    let client = try #require(EngineClient(folder: try installedFolder(), pipeName: engine.name))
    let previews = PreviewConversions(engine: client)
    #expect(previews.request("kifak"))
    engine.wait()  // the stand-in has answered
    Thread.sleep(forTimeInterval: 0.2)
    #expect(previews.arabic(for: "kifak") == nil)  // Enter asks the engine again instead of sending the fallback
}
#endif
