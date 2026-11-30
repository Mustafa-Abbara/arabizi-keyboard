import ArabiziContracts
import ArabiziCore
import ArabiziLLM
import Foundation
import Testing
@testable import ArabiziEngine

let repoRoot = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
let configDirectory = repoRoot.appending(path: "config")
let rulesDirectory = repoRoot.appending(path: "data/rules")
let modelsDirectory = repoRoot.appending(path: "models")
let rules = try! RuleConverter(rulesDirectory: rulesDirectory)  // swiftlint:disable:this force_try
let template = PromptTemplate(prefix: "<P>", suffix: "</P>")

/// A stand-in model: answers from a script and records the prompts it was given.
final class ScriptedModel: TextGenerator, @unchecked Sendable {
    let answer: @Sendable (String) throws -> Generation
    private let lock = NSLock()
    private var _prompts: [String] = []
    var prompts: [String] { lock.withLock { _prompts } }

    init(_ answer: @escaping @Sendable (String) throws -> Generation) { self.answer = answer }

    func generate(_ prompt: String, maxTokens: Int, timeout: Duration) throws -> Generation {
        lock.withLock { _prompts.append(prompt) }
        return try answer(prompt)
    }
}

func finished(_ text: String, _ stop: Generation.Stop = .endOfTurn) -> Generation {
    Generation(text: text, stop: stop, promptTokens: 10, generatedTokens: 5, elapsed: .milliseconds(5))
}

func engine(_ model: ScriptedModel?, maxInputChars: Int? = nil, english: Bool = false,
            abbreviations: Bool = false) throws -> Engine {
    var json = try #require(JSONSerialization.jsonObject(
        with: Data(contentsOf: configDirectory.appending(path: "engine.json"))) as? [String: Any])
    if let maxInputChars { json["max_input_chars"] = maxInputChars }
    let config = try EngineConfig(engine: JSONSerialization.data(withJSONObject: json),
                                  models: Data(contentsOf: configDirectory.appending(path: "models.json")))
    return Engine(config: config, rules: rules, generator: model, template: model == nil ? nil : template,
                  modelState: model == nil ? .off : .ready(id: "scripted"),
                  englishGuard: english ? EnglishGuard(rulesDirectory: rulesDirectory, rules: rules) : nil,
                  abbreviations: abbreviations ? ChatAbbreviations(rulesDirectory: rulesDirectory) : nil)
}

func request(_ text: String) -> ConvertRequest { ConvertRequest(text: text, deadlineMs: 1500) }

@Test func textWithoutLatinLettersPassesThrough() throws {
    let model = ScriptedModel { _ in finished("x") }
    let response = try engine(model).convert(request("١٢٣ 😂"))
    #expect(response.outcome == .passthrough && response.text == "١٢٣ 😂")
    #expect(model.prompts.isEmpty)
}

@Test func withoutAModelTheRulesAnswer() throws {
    let response = try engine(nil).convert(request("kifak, shu 3am ta3mel?"))
    #expect(response.outcome == .fallbackModelUnavailable)
    #expect(response.text == rules.convert("kifak, shu 3am ta3mel?"))
}

@Test func theModelsCheckedAnswerIsUsed() throws {
    let model = ScriptedModel { _ in finished("\"كيفك، شو عم تعمل؟\"\nignored second line") }
    let response = try engine(model).convert(request("kifak, shu 3am ta3mel?"))
    #expect(response.outcome == .model && response.text == "كيفك، شو عم تعمل؟")
    #expect(model.prompts == ["<P>kifak, shu 3am ta3mel?</P>"])  // the saved prompt, nothing else around it
}

@Test func protectedSpansGoBackIntoTheAnswer() throws {
    let model = ScriptedModel { _ in finished("بعت ⟦0⟧ ع ⟦1⟧") }
    let response = try engine(model).convert(request("b3at 100$ 3a www.lau.edu"))
    #expect(model.prompts == ["<P>b3at ⟦0⟧ 3a ⟦1⟧</P>"])
    #expect(response.outcome == .model && response.text == "بعت 100$ ع www.lau.edu")
}

@Test func chatAbbreviationsTheModelWroteInArabicArePutBack() throws {
    let model = ScriptedModel { _ in finished("إيدك شو بدك، تبح") }
    let response = try engine(model, abbreviations: true).convert(request("idk shu badak, tbh"))
    #expect(model.prompts == ["<P>idk shu badak, tbh</P>"])  // the model sees them as typed: no slower
    #expect(response.outcome == .model && response.text == "idk شو بدك، tbh")
}

@Test func theRulesKeepChatAbbreviationsToo() throws {
    let model = ScriptedModel { _ in finished("شو", .deadline) }
    let response = try engine(model, abbreviations: true).convert(request("lol shu 3am ta3mel btw?"))
    #expect(response.outcome == .fallbackTimeout)
    #expect(response.text.hasPrefix("lol ") && response.text.contains(" btw"))
    #expect(response.text.contains(rules.convert("shu 3am ta3mel")))
}

@Test(arguments: [
    (finished("كيفك", .deadline), Outcome.fallbackTimeout),
    (finished("كيفك كيفك كيفك", .maxTokens), .fallbackCheckFailed),
    (finished("كيفك how are you"), .fallbackCheckFailed),  // new Latin words
    (finished("بعت"), .fallbackCheckFailed),  // the placeholder was lost
])
func badAnswersGiveTheRules(answer: Generation, outcome: Outcome) throws {
    let model = ScriptedModel { _ in answer }
    let text = answer.text == "بعت" ? "b3at 100$" : "kifak"
    let (response, reason) = try engine(model).convertExplained(request(text))
    #expect(response.outcome == outcome && response.text == rules.convert(text))
    #expect(reason.map { !$0.contains("how") } ?? false)  // reasons never carry the text
}

@Test(arguments: [
    // An Arabic prefix glued to an English word of the input is split, as SPELLING.md 4 writes it.
    ("shefet el video 3al facebook", "شفت الvideo عالfacebook", "شفت ال video عال facebook", 2),
    ("shefet lvideo", "شفت الvideo", "شفت ال video", 1),  // the input glued it too
    ("b3atlak el link b 100$", "بعتلك الlink ب ⟦0⟧", "بعتلك ال link ب 100$", 1),  // placeholders survive
])
func mixedTokensAreSplit(input: String, answer: String, repaired: String, count: Int) throws {
    let model = ScriptedModel { _ in finished(answer) }
    let (response, reason) = try engine(model).convertExplained(request(input))
    #expect(response.outcome == .model && response.text == repaired)
    #expect(reason == "repaired: \(count) token(s)")
}

/// Found from a trace (docs/OBSERVABILITY.md, "A fault found from a trace"): dev hw-0019 fell back to the rules
/// because the model wrote `régime` for the typed `regime`, and the repair looked for `rgime`.
@Test(arguments: [
    ("3amte 3emle regime mn 3 snen", "عمتي عاملة régime من ⟦0⟧ سنين", "عمتي عاملة regime من 3 سنين"),
    ("Cafe hala2?", "Café هلق؟", "Cafe هلق؟"),  // the typed capital is kept
])
func anInputWordWrittenWithAccentsGetsItsTypedSpellingBack(input: String, answer: String, repaired: String) throws {
    let model = ScriptedModel { _ in finished(answer) }
    let (response, reason) = try engine(model).convertExplained(request(input))
    #expect(response.outcome == .model && response.text == repaired)
    #expect(reason == "repaired: 1 token(s)")
}

@Test func anAccentedWordThatWasNotTypedStillGivesTheRules() throws {
    let model = ScriptedModel { _ in finished("كيفك café") }
    let response = try engine(model).convert(request("kifak"))
    #expect(response.outcome == .fallbackCheckFailed && response.text == rules.convert("kifak"))
}

@Test func aMisreadArabiziWordLeftInLatinIsConvertedByTheRules() throws {
    // `3a` + `jen` looks like a prefix glued to an English word, but `jen` is short and not kept in Latin.
    let model = ScriptedModel { _ in finished("اللت و Jen") }
    let response = try engine(model).convert(request("lat wel 3ajen"))
    #expect(response.outcome == .model && response.text == "اللت و " + rules.convert("3ajen"))
}

@Test func anInventedWordIsReplacedByTheRulesForItsInputWord() throws {
    let model = ScriptedModel { _ in finished("عجبني ال program") }
    let response = try engine(model).convert(request("3ajabne l programe"))
    #expect(response.outcome == .model && response.text == "عجبني ال " + rules.convert("programe"))
}

@Test(arguments: [
    ("kifak", "كيفك the"),  // no input word holds "the", and the answer has more words than the input
    ("programe w programs ktir", "برنامج program"),  // two input words hold "program", and the counts differ
])
func untraceableLatinStillGivesTheRules(input: String, answer: String) throws {
    let model = ScriptedModel { _ in finished(answer) }
    let response = try engine(model).convert(request(input))
    #expect(response.outcome == .fallbackCheckFailed && response.text == rules.convert(input))
}

@Test func anUntraceableWordTakesTheRulesForTheInputWordInTheSamePosition() throws {
    // Two input words hold "program", so the invented word cannot be traced; the answer has as many words as the
    // input, so the word in the same position is converted by the rules and the model's other words are kept.
    let model = ScriptedModel { _ in finished("برنامج و program") }
    let response = try engine(model).convert(request("programe w programs"))
    #expect(response.outcome == .model && response.text == "برنامج و " + rules.convert("programs"))
}

@Test func plainEnglishIsLeftAloneAndNeverReachesTheModel() throws {
    let model = ScriptedModel { _ in finished("never used") }
    let text = "why is it converting the sentence in paran to arabic (also the one after)"
    let response = try engine(model, english: true).convert(request(text))
    #expect(response.outcome == .passthrough && response.text == text)
    #expect(model.prompts.isEmpty)
    // Without the guard the same text goes to the model, as before.
    #expect(try engine(ScriptedModel { _ in finished("عادي") }).convert(request(text)).text != text)
    // Arabizi with English words in it still goes to the model.
    let mixed = try engine(ScriptedModel { _ in finished("شو الـ meeting") }, english: true)
        .convert(request("shu el meeting"))
    #expect(mixed.outcome == .model)
}

@Test func aFailingModelGivesTheRules() throws {
    let model = ScriptedModel { _ in throw LlamaError.decodeFailed(-1) }
    let response = try engine(model).convert(request("kifak"))
    #expect(response.outcome == .fallbackModelUnavailable && response.text == rules.convert("kifak"))
}

@Test func tooLongInputSkipsTheModel() throws {
    let model = ScriptedModel { _ in finished("x") }
    let response = try engine(model, maxInputChars: 10).convert(request("kifak, shu 3am ta3mel?"))
    #expect(response.outcome == .fallbackModelUnavailable && model.prompts.isEmpty)
}

@Test(arguments: [
    ("<think>\nplanning\n</think>\n\nكيفك", "كيفك"),
    ("  \n«كيفك»  \nsecond", "كيفك"),
    ("", ""),
])
func cleanKeepsTheFirstLineWithoutQuotesOrThinking(raw: String, clean: String) {
    #expect(Engine.clean(raw) == clean)
}

@Test func aModelFileWithTheWrongHashIsNotUsed() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data("not a model".utf8).write(to: folder.appending(path: "arabizi-llama3.2-1b-v1-Q4_K_M.gguf"))
    var json = try #require(JSONSerialization.jsonObject(
        with: Data(contentsOf: configDirectory.appending(path: "engine.json"))) as? [String: Any])
    json["model"] = "arabizi-llama3.2-1b-v1"
    json["features"] = ["use_model": true]
    let config = try EngineConfig(engine: JSONSerialization.data(withJSONObject: json),
                                  models: Data(contentsOf: configDirectory.appending(path: "models.json")))
    let loaded = try Engine.load(config: config, rulesDirectory: rulesDirectory, modelsDirectory: folder)
    guard case .unavailable(let id, let reason) = loaded.modelState else {
        Issue.record("expected unavailable, got \(loaded.modelState)")
        return
    }
    #expect(id == "arabizi-llama3.2-1b-v1" && reason.contains("SHA-256"))
    #expect(loaded.convert(request("kifak")).outcome == .fallbackModelUnavailable)
}

// MARK: - the real fine-tuned model (skipped when models/ does not have it, as on CI)

let realModelPresent = FileManager.default.fileExists(
    atPath: modelsDirectory.appending(path: "arabizi-llama3.2-1b-v1-Q4_K_M.gguf").path)

@Test(.enabled(if: realModelPresent, "fine-tuned Llama not in models/"))
func realEngineConvertsWithTheFineTunedModel() throws {
    var json = try #require(JSONSerialization.jsonObject(
        with: Data(contentsOf: configDirectory.appending(path: "engine.json"))) as? [String: Any])
    json["model"] = "arabizi-llama3.2-1b-v1"
    json["features"] = ["use_model": true]
    let config = try EngineConfig(engine: JSONSerialization.data(withJSONObject: json),
                                  models: Data(contentsOf: configDirectory.appending(path: "models.json")))
    let real = try Engine.load(config: config, rulesDirectory: rulesDirectory, modelsDirectory: modelsDirectory,
                               verifyModelHash: false)  // the SHA-256 path is tested above; reading 0.8 GB is slow
    #expect(real.modelState == .ready(id: "arabizi-llama3.2-1b-v1"))
    // A public validation row; the run's training-time sample is the reference (FineTunedParityTests).
    let response = real.convert(ConvertRequest(text: "kifik ya sabiyye? shu hal jamal el yom?", deadlineMs: 10_000))
    #expect(response.outcome == .model)
    #expect(response.text == "كيفك يا سبيقة؟ شو هالجمال اليوم؟")
}

private func sure(_ text: String, _ confidence: [Double]) -> Generation {
    Generation(text: text, stop: .endOfTurn, promptTokens: 10, generatedTokens: 5, elapsed: .milliseconds(5),
               wordConfidence: confidence)
}

@Test func theAnswerSaysHowSureTheModelWasOfEachWord() throws {
    let model = ScriptedModel { _ in sure("شو عم تعمل", [0.9, 0.95, 0.4]) }
    let response = try engine(model).convert(request("shu 3am ta3mel"))
    #expect(response.outcome == .model && response.wordConfidence == [0.9, 0.95, 0.4])
}

@Test func noConfidenceWhenTheWordsDoNotLineUp() throws {
    let model = ScriptedModel { _ in sure("شو عم تعمل", [0.9, 0.4]) }
    let response = try engine(model).convert(request("shu 3am ta3mel"))
    #expect(response.outcome == .model && response.wordConfidence == nil)
}

/// A stand-in model that records whether each conversion was allowed to reuse the last one (ADR 0037).
final class ReuseRecordingModel: TextGenerator, @unchecked Sendable {
    private let lock = NSLock()
    private var _reuse: [Bool] = []
    var reuse: [Bool] { lock.withLock { _reuse } }

    func generate(_ prompt: String, maxTokens: Int, timeout: Duration) throws -> Generation {
        try generate(prompt, maxTokens: maxTokens, timeout: timeout, reuseLast: true)
    }

    func generate(_ prompt: String, maxTokens: Int, timeout: Duration, reuseLast: Bool) throws -> Generation {
        lock.withLock { _reuse.append(reuseLast) }
        return finished("كيفك")
    }
}

@Test func aRequestCanAskForAConversionOnItsOwn() throws {
    let model = ReuseRecordingModel()
    let config = try EngineConfig(configDirectory: configDirectory)
    let engine = Engine(config: config, rules: rules, generator: model, template: template,
                        modelState: .ready(id: "scripted"))
    _ = engine.convert(ConvertRequest(text: "kifak", deadlineMs: 1500))
    _ = engine.convert(ConvertRequest(text: "kifak", deadlineMs: 1500, incremental: false))
    _ = engine.convert(ConvertRequest(text: "kifak", deadlineMs: 1500, incremental: true))
    #expect(model.reuse == [true, false, true])
}
