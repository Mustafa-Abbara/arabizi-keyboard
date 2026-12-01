import ArabiziContracts
import ArabiziCore
import Foundation
import os

/// The keyboard's side of the engine service (roadmap P5 step 5, ADR 0020): send the Latin text, wait at most the
/// deadline plus a margin, and return the converted text, or nil so the keyboard uses its own rules. The service
/// starts on the rules and loads the model in the background, so the first Enter after login is never slow.
/// Logs only outcomes, timings and the service status: never the text.
/// One link to the service: what to call, and what keeps the connection alive.
public struct EngineLink: @unchecked Sendable {
    public let service: ArabiziEngineServiceProtocol
    let connection: AnyObject?

    public init(service: ArabiziEngineServiceProtocol, keeping connection: AnyObject? = nil) {
        self.service = service
        self.connection = connection
    }
}

public final class EngineClient: @unchecked Sendable {  // `link` is behind `lock`
    private let log = Logger(subsystem: "lb.aub.arabizi", category: "ime")
    private let lock = NSLock()
    private var link: EngineLink?
    private let config: EngineConfig
    private let encoder = Contract.encoder()
    /// How long past the deadline the keyboard waits for the reply (the rule fallback inside the service).
    static let replyMarginMs = 500
    /// Opens a link to the service and calls `lost` when it ends (a crash, the service quitting): the bundled XPC
    /// service in the keyboard, a fake in tests. nil when no link can be made.
    private let connect: @Sendable (_ lost: @escaping @Sendable () -> Void) -> EngineLink?
    /// The keyboard's "Faster preview" setting (ADR 0037), asked for each conversion; on unless the keyboard says no.
    private let fasterPreview: @Sendable () -> Bool

    /// nil when the bundled config cannot be read: the keyboard then keeps to its own rules.
    public convenience init?(resources: URL, fasterPreview: @escaping @Sendable () -> Bool = { true }) {
        guard let config = try? EngineConfig(configDirectory: resources) else {
            Logger(subsystem: "lb.aub.arabizi", category: "ime").error("engine config not readable: rules only")
            return nil
        }
        let log = Logger(subsystem: "lb.aub.arabizi", category: "ime")
        self.init(config: config, fasterPreview: fasterPreview) { lost in
            let connection = NSXPCConnection(serviceName: EngineService.name)
            connection.remoteObjectInterface = NSXPCInterface(with: ArabiziEngineServiceProtocol.self)
            connection.invalidationHandler = lost
            connection.resume()
            guard let service = connection.remoteObjectProxyWithErrorHandler({ error in
                log.error("engine service error: \(String(describing: error), privacy: .public)")
            }) as? ArabiziEngineServiceProtocol else { return nil }
            return EngineLink(service: service, keeping: connection)
        }
    }

    public init(config: EngineConfig, fasterPreview: @escaping @Sendable () -> Bool = { true },
                connect: @escaping @Sendable (_ lost: @escaping @Sendable () -> Void) -> EngineLink?) {
        self.config = config
        self.fasterPreview = fasterPreview
        self.connect = connect
    }

    /// The current link, or a new one when there is none (the first message, or the next one after a crash).
    private func proxy() -> ArabiziEngineServiceProtocol? {
        lock.withLock {
            if link == nil {
                link = connect { [weak self] in self?.lock.withLock { self?.link = nil } }
            }
            return link?.service
        }
    }

    /// Starts the service early (it loads the model in the background) and logs its status, network probe included.
    public func warmUp() {
        proxy()?.status { [log] data in
            log.info("engine status: \(String(decoding: data, as: UTF8.self), privacy: .public)")
        }
    }

    public func convert(_ text: String) -> String? {
        respond(text)?.text
    }

    /// The service's whole answer (its text and how it was made: the model, or the service's own rule fallback), or
    /// nil when it did not answer in time.
    public func respond(_ text: String) -> ConvertResponse? {
        let deadlineMs = config.deadlineMs(for: text)  // longer messages get longer (ADR 0025)
        // "Faster preview" switched off: the service converts every text on its own.
        let incremental: Bool? = fasterPreview() ? nil : false
        let asked = ConvertRequest(text: text, deadlineMs: deadlineMs, incremental: incremental)
        guard let proxy = proxy(), let request = try? encoder.encode(asked) else { return nil }
        let box = ReplyBox()
        proxy.convert(request) { data in box.set(data) }
        guard let data = box.wait(milliseconds: deadlineMs + Self.replyMarginMs),
              let response = try? JSONDecoder().decode(ConvertResponse.self, from: data) else {
            log.error("engine service did not answer in time: rules in the keyboard")
            return nil
        }
        // An answer to another request is never taken for this one's (API_CONTRACTS.md): the rules answer instead.
        guard response.id == asked.id else {
            log.error("engine service answered another request: rules in the keyboard")
            return nil
        }
        log.info("converted by the engine: \(response.outcome.rawValue, privacy: .public) in \(response.latencyMs) ms")
        return response
    }

    /// How long past the guesses' deadline the keyboard waits for them (the service may be finishing a conversion).
    static let guessMarginMs = 300

    /// The model's guesses for the word after `before` in its answer to `text` (ADR 0036 #5), best first; nil when
    /// there are none in time (no service, no model yet, the deadline passed): the ↑ list then stays as it is.
    public func wordGuesses(_ text: String, before: String) -> WordGuesses.Guesses? {
        let deadlineMs = WordGuesses.deadlineMs
        let asked = WordGuessRequest(text: text, before: before, count: WordGuesses.count, deadlineMs: deadlineMs)
        guard let proxy = proxy(), let request = try? encoder.encode(asked) else { return nil }
        let box = ReplyBox()
        proxy.wordGuesses(request) { data in box.set(data) }
        guard let data = box.wait(milliseconds: deadlineMs + Self.guessMarginMs),
              let response = try? JSONDecoder().decode(WordGuessResponse.self, from: data),
              response.id == asked.id else {  // an answer to another request is not this one's
            log.info("no word guesses in time")
            return nil
        }
        log.info("word guesses: \(response.outcome.rawValue, privacy: .public), \(response.guesses.count) in \(response.latencyMs) ms")
        guard response.outcome == .model else { return nil }
        return response.guesses.map { (word: $0.word, logProbability: $0.logProbability) }
    }
}

/// The reply of one XPC call, handed from the XPC queue to the waiting keyboard thread.
private final class ReplyBox: @unchecked Sendable {  // `data` is behind `lock`
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var data: Data?

    func set(_ value: Data) {
        lock.withLock { data = value }
        semaphore.signal()
    }

    func wait(milliseconds: Int) -> Data? {
        guard semaphore.wait(timeout: .now() + .milliseconds(milliseconds)) == .success else { return nil }
        return lock.withLock { data }
    }
}
