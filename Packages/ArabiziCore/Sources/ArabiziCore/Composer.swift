import Foundation

/// What a key press means to the keyboard, independent of AppKit.
public enum Key: Equatable, Sendable {
    /// One printable character (letters, digits, punctuation, space).
    case text(String)
    case enter
    case backspace
    case escape
    /// ⌘Z: undoes the last conversion when nothing happened since, otherwise the app's own undo.
    case undo
    /// ⌥Enter: converts the selected text in place (or the underlined text, like Enter).
    case convertSelection
    /// ⌥Tab right after a conversion: other spellings for its words (ADR 0027).
    case suggest
    /// ← and → (they move between words while suggestions are shown).
    case arrowLeft
    case arrowRight
    /// Tab and ⇧Tab (they change the last letter while a word is spelled; otherwise like `other`).
    case tab
    case backtab
    /// ↓ and ↑ (they move through the candidate window while it is shown; otherwise like `other`).
    case arrowDown
    case arrowUp
    /// Anything else: other keys, shortcuts with Command/Control/Option.
    case other
}

/// Facts about the text field that only the app can answer. The controller fills in what a key needs.
public struct Context: Equatable, Sendable {
    /// Password field: never compose.
    public var secureInput: Bool
    /// The cursor is still right after the last converted text, with nothing selected.
    public var cursorAtLastConversion: Bool
    /// The selected text, for ⌥Enter. nil when nothing is selected or the app cannot tell us.
    public var selectedText: String?

    public init(secureInput: Bool = false, cursorAtLastConversion: Bool = false, selectedText: String? = nil) {
        self.secureInput = secureInput
        self.cursorAtLastConversion = cursorAtLastConversion
        self.selectedText = selectedText
    }
}

/// What the input method must do in the app after a key press.
public enum Effect: Equatable, Sendable {
    /// Let the app handle the key (e.g. Enter on an empty buffer sends the message).
    case pass
    /// Swallow the key and change nothing. Used for ⌥Enter when there is nothing to convert: passing it on
    /// would let the app type a new line over the selection and delete it.
    case consume
    /// Show this text as underlined marked text; the key is consumed.
    case update(marked: String)
    /// Insert this text into the app and clear the marked text; the key is consumed.
    case commit(String)
    /// Insert this text, then let the app handle the key too.
    case commitAndPass(String)
    /// Replace the selected text with this text; the key is consumed.
    case replaceSelection(String)
    /// Replace the last `replacingLength` UTF-16 units before the cursor (the converted text) with
    /// this underlined text, so the user is composing again; the key is consumed.
    case restore(marked: String, replacingLength: Int)
    /// Show the converted text as marked text with one word selected (UTF-16 range) and offer `candidates` for
    /// it. `replacingLength`: on the first call, the converted text before the cursor that the marked text
    /// replaces; nil when the marked text is already there. The key is consumed.
    case suggest(marked: String, selected: Range<Int>, candidates: [String], replacingLength: Int?)
    /// Insert this text, then show `marked` as underlined text (a letter typed while suggestions were shown).
    case commitAndCompose(String, marked: String)
}

/// What suggestions need from the outside (ADR 0027): spellings for a word, which typed word each shown word
/// came from, where a correction goes, and the letters for spelling a word (nil: no spelling).
public struct Suggester: Sendable {
    public let candidates: @Sendable (_ shown: String, _ latin: String?) -> [String]
    public let align: @Sendable (_ latin: [String], _ shown: [String]) -> [Range<Int>?]
    public let record: @Sendable (Correction) -> Void
    public let now: @Sendable () -> Date
    public let spelling: SpellingOptions?
    /// Whether a shown word (with the typed words it came from) is likely wrong: suggestions start on it.
    public let doubtful: @Sendable (_ shown: String, _ latin: String?) -> Bool
    /// How sure the model was of each word of a converted text (the engine's `wordConfidence`), or nil when unknown.
    /// When known, suggestions start on the least sure word.
    public let confidence: @Sendable (_ converted: String) -> [Double]?
    /// The model's guesses for a word (ADR 0036 #5), asked in the background by the keyboard; nil: never asked.
    public let guesses: WordGuesses?
    /// The spellings for a word with the model's guesses among them (the ↑ list's first source); used once the
    /// guesses have arrived. nil: the guesses are never used.
    public let candidatesWithGuesses: (@Sendable (_ shown: String, _ latin: String?, _ guesses: WordGuesses.Guesses)
        -> [String])?
    /// The one merge/split entry for word `index` (ADR 0041): the converted words, and the typed words each came
    /// from. nil: never offered.
    public let spanEntry: (@Sendable (_ words: [String], _ index: Int, _ latins: [String?]) -> CandidateList.SpanEntry?)?

    public init(candidates: @escaping @Sendable (String, String?) -> [String],
                align: @escaping @Sendable ([String], [String]) -> [Range<Int>?],
                record: @escaping @Sendable (Correction) -> Void,
                now: @escaping @Sendable () -> Date = { Date() },
                spelling: SpellingOptions? = nil,
                doubtful: @escaping @Sendable (String, String?) -> Bool = { _, _ in false },
                confidence: @escaping @Sendable (String) -> [Double]? = { _ in nil },
                guesses: WordGuesses? = nil,
                candidatesWithGuesses: (@Sendable (String, String?, WordGuesses.Guesses) -> [String])? = nil,
                spanEntry: (@Sendable ([String], Int, [String?]) -> CandidateList.SpanEntry?)? = nil) {
        self.candidates = candidates
        self.align = align
        self.record = record
        self.now = now
        self.spelling = spelling
        self.doubtful = doubtful
        self.confidence = confidence
        self.guesses = guesses
        self.candidatesWithGuesses = candidatesWithGuesses
        self.spanEntry = spanEntry
    }

    /// Whether the model's guesses are asked for at all.
    var usesGuesses: Bool { guesses != nil && candidatesWithGuesses != nil }
}

/// Suggestions being shown for one conversion.
struct SuggestionSession: Equatable {
    let latin: String
    let latinWords: [String]
    var words: [String]
    let alignment: [Range<Int>?]
    var index: Int
    var candidates: [String]
    let original: String
    /// Set while the selected word is spelled letter by letter (⌥Tab a second time).
    var speller: Speller?
    /// The candidate moved to with ↓/↑ (Enter takes it); nil until an arrow is pressed.
    var highlighted: Int?
    /// Opened with ↑ while typing, before anything was converted into the app: Esc, Backspace or a letter go back
    /// to the Latin text instead of committing the Arabic.
    var beforeSending = false
    /// The model's guesses are already in `candidates` (or there were none for this word).
    var guessed = false
    /// The merge/split entry among `candidates` (ADR 0041), if any.
    var span: CandidateList.SpanEntry?

    /// The words with `candidate` in place of the selected word: the merge entry replaces it and its neighbour
    /// (the selection moves onto the merged word), any other candidate the word alone (a split's space included).
    func showing(_ candidate: String) -> SuggestionSession {
        var shown = self
        if let span, span.text == candidate, span.step != 0, words.indices.contains(index + span.step) {
            let low = min(index, index + span.step), high = max(index, index + span.step)
            shown.words.replaceSubrange(low...high, with: [WordParts(words[low]).lead + candidate + WordParts(words[high]).trail])
            shown.index = low
        } else {
            shown.words[index] = WordParts(words[index]).with(candidate)
        }
        return shown
    }

    /// `list` with the merge/split entry in its last Arabic place (before the typed word), when there is one.
    func placing(_ list: [String]) -> [String] {
        guard let span, !list.contains(span.text) else { return list }
        let latinLast = list.last.map { !CandidateList.hasArabicLetter($0) } ?? false
        var body = latinLast ? Array(list.dropLast()) : list
        let places = CandidateList.listLength - (latinLast ? 1 : 0)
        if body.count >= places { body = Array(body.prefix(places - 1)) }
        body.append(span.text)
        return latinLast ? body + [list.last!] : body
    }

    var text: String { words.joined(separator: " ") }

    /// The UTF-16 range of word `index` in `text`.
    var selected: Range<Int> {
        let start = words[..<index].reduce(0) { $0 + $1.utf16.count + 1 }
        return start..<(start + words[index].utf16.count)
    }

    /// The typed words shown word `i` came from (one, or a run like `el shr` for الشر).
    func latinWord(_ i: Int) -> String? { alignment[i].map { latinWords[$0].joined(separator: " ") } }

    /// What the model is asked about word `i` (ADR 0036 #5): the message as typed and the words shown before it.
    func query(_ i: Int) -> GuessQuery {
        GuessQuery(text: latin, before: words[..<i].joined(separator: " "), shown: words[i], latin: latinWord(i))
    }
}

/// The last conversion, kept for exactly one key press so ⌘Z can bring the Latin back.
public struct Conversion: Equatable, Sendable {
    public let latin: String
    public let converted: String
}

/// The Phase 1 typing behaviour (roadmap P1 step 2): type Latin, Enter converts, Enter again sends.
public struct Composer {
    public private(set) var buffer = "" {
        didSet { caret = nil }  // a new text puts the cursor at its end; typing and the arrows set it after
    }
    /// Where the cursor is in `buffer`, in characters from the start; nil at the end. ← and → move it while typing,
    /// so a typo can be fixed without leaving the sentence.
    private var caret: Int?
    /// Whether ← → and clicks move the cursor inside the sentence being typed (both keyboards turn it on). Off, they
    /// end the sentence in Latin and go to the app.
    public var cursorMoves = false
    /// The cursor's place in `buffer`, in UTF-16 units, for the app's marked text.
    public var cursor: Int {
        guard let caret else { return buffer.utf16.count }
        return buffer.prefix(caret).utf16.count
    }
    private var caretIndex: String.Index { caret.map { buffer.index(buffer.startIndex, offsetBy: $0) } ?? buffer.endIndex }

    /// Moves the cursor to `offset` (UTF-16 units into `buffer`, as an app reports a click in the marked text).
    /// nil when nothing is being typed.
    public mutating func moveCursor(to offset: Int) -> Effect? {
        guard cursorMoves, !buffer.isEmpty, session == nil else { return nil }
        let units = buffer.utf16
        let clamped = min(max(offset, 0), units.count)
        guard let index = units.index(units.startIndex, offsetBy: clamped, limitedBy: units.endIndex)?
            .samePosition(in: buffer) else { return nil }
        let place = buffer.distance(from: buffer.startIndex, to: index)
        caret = place == buffer.count ? nil : place
        return .update(marked: buffer)
    }
    public private(set) var lastConversion: Conversion?
    /// True while suggestions are shown.
    public var isSuggesting: Bool { session != nil }
    /// Which word is selected while suggestions are shown, and of how many (for logs: positions only, no text).
    public var selectedWord: (index: Int, count: Int)? { session.map { ($0.index, $0.words.count) } }
    /// The selected word as shown, and the typed words it came from, while suggestions are shown.
    public var selectedText: (shown: String, latin: String?)? {
        session.map { (WordParts($0.words[$0.index]).core, $0.latinWord($0.index)) }
    }
    /// While fixing before sending (↑) and not spelling: the words as shown (a spelling moved to with ↓/↑ in
    /// place), which one is selected, and the typed text, so the preview can stay on screen around the chips.
    public var fixingBeforeSending: (words: [String], index: Int, latin: String)? {
        guard let current = session, current.beforeSending, current.speller == nil else { return nil }
        let shown = current.highlighted.map { current.showing(current.candidates[$0]) } ?? current
        return (shown.words, shown.index, current.latin)
    }
    /// While suggestions are shown: the sentence as typed (words joined by one space), and the UTF-16 range of the
    /// typed word(s) the selected word came from (nil when it cannot be traced), so the chip row can show what the
    /// user wrote and where they are in it.
    public var typedSentence: (text: String, selected: Range<Int>?)? {
        guard let current = session else { return nil }
        let text = current.latinWords.joined(separator: " ")
        guard current.index < current.alignment.count, let source = current.alignment[current.index],
              source.lowerBound < current.latinWords.count, source.upperBound <= current.latinWords.count else {
            return (text, nil)
        }
        let start = current.latinWords[..<source.lowerBound].reduce(0) { $0 + $1.utf16.count + 1 }
        let length = current.latinWords[source].joined(separator: " ").utf16.count
        return (text, start..<(start + length))
    }
    /// True while the selected word is spelled letter by letter.
    public var isSpelling: Bool { session?.speller != nil }
    /// The spellings currently offered (for the candidate window); while spelling, the letters for the last key.
    public var currentCandidates: [String] { session?.speller?.labels ?? session?.candidates ?? [] }
    /// Which of `currentCandidates` is highlighted now (the letter chosen while spelling, or the one moved to with ↓/↑).
    public var currentChoice: Int? { session?.speller != nil ? session?.speller?.choice : session?.highlighted }
    /// The word the model's guesses are wanted for now (ADR 0036 #5): the selected word while its list shows
    /// without them. The keyboard asks for them (`Suggester.guesses`) and calls `guessesArrived()` when they come.
    public var guessQuery: GuessQuery? {
        guard let current = session, current.speller == nil, !current.guessed, suggester?.usesGuesses == true
        else { return nil }
        return current.query(current.index)
    }
    private var session: SuggestionSession?
    private let convert: @Sendable (String) -> String
    /// A conversion already made for exactly this text (the live preview), used instead of converting again.
    private let ready: @Sendable (String) -> String?
    private let suggester: Suggester?
    private let now: @Sendable () -> Date
    /// Until when an Enter on an empty buffer is held back after a conversion. Timed, not counted in keys: every Enter
    /// before it is held, so holding Enter or pressing it several times during a slow conversion sends nothing.
    /// Separate from `lastConversion`, which lasts exactly one key for ⌘Z.
    private var holdEnterUntil: Date?

    /// The least time between a conversion appearing and an Enter that sends it. Sending is the person's second
    /// Enter, after reading the Arabic; an Enter sooner than this was pressed before the Arabic could be read: a
    /// double tap, or a key queued while a slow conversion ran (0.8 to 2.5 s on a laptop's processor), which would
    /// otherwise send a message nobody read. People take at least about 0.2 s just to react to a change on screen, so
    /// 0.3 s stops only Enters that cannot follow a reading (docs/THREAT_MODEL.md, "Security tests").
    public static let minimumReadTime: TimeInterval = 0.3

    public init(convert: @escaping @Sendable (String) -> String, suggester: Suggester? = nil,
                ready: @escaping @Sendable (String) -> String? = { _ in nil },
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.convert = convert
        self.suggester = suggester
        self.ready = ready
        self.now = now
    }

    public mutating func handle(_ key: Key, context: Context = Context()) -> Effect {
        // A conversion can only be undone by the very next key press.
        let previous = lastConversion
        lastConversion = nil
        if session != nil {
            return handleSuggestion(key)
        }
        if context.secureInput {
            // Password fields: never show or keep anything; hand back what was typed before, unchanged.
            return buffer.isEmpty ? .pass : .commitAndPass(take())
        }
        switch key {
        case .text(let character):
            if buffer.isEmpty && character == " " {
                return .pass
            }
            let at = caret
            buffer.insert(contentsOf: character, at: caretIndex)
            if let at { caret = at + character.count }
            return .update(marked: buffer)
        case .enter:
            if buffer.isEmpty, let until = holdEnterUntil {
                if now() < until { return .consume }  // too soon to have read the conversion: not sent
                holdEnterUntil = nil
            }
            return buffer.isEmpty ? .pass : .commit(convertAndRemember(take()))
        case .convertSelection:
            if !buffer.isEmpty {
                return .commit(convertAndRemember(take()))
            }
            guard let selected = context.selectedText, selected.contains(where: \.isLetter) else { return .consume }
            return .replaceSelection(convertAndRemember(selected))
        case .undo:
            if !buffer.isEmpty {
                return .commitAndPass(take())
            }
            guard let previous, context.cursorAtLastConversion else { return .pass }
            buffer = previous.latin
            return .restore(marked: buffer, replacingLength: previous.converted.utf16.count)
        case .escape:
            return buffer.isEmpty ? .pass : .commit(take())
        case .backspace:
            guard !buffer.isEmpty else { return .pass }
            let at = caret
            guard at != 0 else { return .consume }  // at the start of the sentence: nothing before it to delete
            buffer.remove(at: buffer.index(before: caretIndex))
            if let at { caret = at - 1 }
            return .update(marked: buffer)
        case .arrowLeft where cursorMoves && !buffer.isEmpty, .arrowRight where cursorMoves && !buffer.isEmpty:
            // Inside the sentence being typed: the cursor moves, the sentence stays (and so does the preview).
            let place = (caret ?? buffer.count) + (key == .arrowLeft ? -1 : 1)
            let clamped = min(max(place, 0), buffer.count)
            caret = clamped == buffer.count ? nil : clamped
            return .update(marked: buffer)
        case .arrowUp where !buffer.isEmpty:
            // Fix before sending: the Arabic of what is typed, with the last word selected, before it is committed.
            let latin = buffer
            guard var started = startSuggesting(Conversion(latin: latin, converted: oneLineConversion(latin)))
            else { return .consume }
            started.beforeSending = true
            buffer = ""
            session = started
            return .suggest(marked: started.text, selected: started.selected, candidates: started.candidates,
                            replacingLength: nil)
        case .arrowUp:
            // Right after a conversion (or a fix), ↑ fixes a word in it, like ⌥Tab; otherwise it is the app's ↑.
            guard let previous, context.cursorAtLastConversion, let started = startSuggesting(previous) else {
                return .pass
            }
            session = started
            return .suggest(marked: started.text, selected: started.selected, candidates: started.candidates,
                            replacingLength: previous.converted.utf16.count)
        case .suggest:
            guard buffer.isEmpty else { return .commit(convertAndRemember(take())) }
            guard let previous, context.cursorAtLastConversion, let started = startSuggesting(previous) else {
                lastConversion = previous
                return .consume
            }
            session = started
            return .suggest(marked: started.text, selected: started.selected, candidates: started.candidates,
                            replacingLength: previous.converted.utf16.count)
        case .arrowLeft, .arrowRight, .arrowDown, .tab, .backtab, .other:
            return buffer.isEmpty ? .pass : .commitAndPass(take())
        }
    }

    /// The candidate window moved its highlight to `candidate` after ↓/↑: follow it, so the text shows that spelling
    /// (or, while spelling, that letter) and Enter takes it. nil when nothing changes.
    public mutating func highlight(_ candidate: String) -> Effect? {
        guard var current = session else { return nil }
        if let speller = current.speller {
            guard let index = speller.labels.firstIndex(of: candidate), index != speller.choice else { return nil }
            current.speller?.choose(candidate)
            session = current
            return spellingEffect(current)
        }
        guard let index = current.candidates.firstIndex(of: candidate), index != current.highlighted else { return nil }
        current.highlighted = index
        session = current
        let shown = current.showing(candidate)
        return .suggest(marked: shown.text, selected: shown.selected, candidates: current.candidates,
                        replacingLength: nil)
    }

    /// A spelling (or, while spelling, a letter) clicked in the candidate window.
    public mutating func pick(_ candidate: String) -> Effect {
        guard var current = session else { return .pass }
        if current.speller != nil {
            guard current.speller?.choose(candidate) == true else { return .consume }
            session = current
            return spellingEffect(current)
        }
        guard let index = current.candidates.firstIndex(of: candidate) else { return .consume }
        return handle(.text(String(index + 1)))
    }

    private func startSuggesting(_ conversion: Conversion) -> SuggestionSession? {
        guard let suggester, var session = opening(conversion) else { return nil }
        list(&session, suggester)
        return session
    }

    /// The suggestions for `conversion` without their list: on the word they open on.
    private func opening(_ conversion: Conversion) -> SuggestionSession? {
        guard let suggester else { return nil }
        // The words without direction marks; they are put back when the fixed text is committed.
        let words = DirectionMarks.removed(conversion.converted).components(separatedBy: " ")
        let latinWords = conversion.latin.split(whereSeparator: \.isWhitespace).map(String.init)
        let alignment = suggester.align(latinWords, words)
        var session = SuggestionSession(latin: conversion.latin, latinWords: latinWords, words: words,
                                        alignment: alignment, index: 0, candidates: [], original: conversion.converted)
        // Start on the word the model was least sure of, when the engine said; else on the first word that looks
        // wrong, else on the last word (the one just typed is the usual suspect), even without candidates: any
        // word can be spelled.
        let lettered = words.indices.filter { words[$0].contains(where: \.isLetter) }
        guard let last = lettered.last else { return nil }
        let start: Int
        if let sure = suggester.confidence(words.joined(separator: " ")), sure.count == words.count,
           let leastSure = lettered.min(by: { sure[$0] != sure[$1] ? sure[$0] < sure[$1] : $0 < $1 }) {
            start = leastSure
        } else {
            start = lettered.first { suggester.doubtful(words[$0], session.latinWord($0)) } ?? last
        }
        session.index = start
        return session
    }

    /// The list for the selected word: with the model's guesses when they are already here (the user came back to it), else the
    /// instant list, re-ranked when they arrive (`guessesArrived`).
    private func list(_ session: inout SuggestionSession, _ suggester: Suggester) {
        let i = session.index
        session.highlighted = nil
        session.span = suggester.spanEntry?(session.words, i, session.words.indices.map { session.latinWord($0) })
        defer { session.candidates = session.placing(session.candidates) }
        if let guesses = suggester.guesses?.guesses(for: session.query(i)),
           let withGuesses = suggester.candidatesWithGuesses {
            session.candidates = guesses.isEmpty ? suggester.candidates(session.words[i], session.latinWord(i))
                                                 : withGuesses(session.words[i], session.latinWord(i), guesses)
            session.guessed = true
        } else {
            session.candidates = suggester.candidates(session.words[i], session.latinWord(i))
            session.guessed = false
        }
    }

    /// The model's guesses for the selected word have arrived (`guessQuery`): its list re-ranked with them, the
    /// highlighted spelling and those above it kept in place, so the word shown and a number already read stay
    /// right. nil when nothing changes: the guesses are not here (late, or none in time: the instant list stays),
    /// the user moved to another word, closed the list or is spelling.
    public mutating func guessesArrived() -> Effect? {
        guard let query = guessQuery, var current = session, let suggester,
              let guesses = suggester.guesses?.guesses(for: query), let withGuesses = suggester.candidatesWithGuesses
        else { return nil }
        current.guessed = true
        let before = current.candidates
        if !guesses.isEmpty {
            let reranked = current.placing(withGuesses(current.words[current.index], current.latinWord(current.index), guesses))
            current.candidates = WordGuesses.merged(instant: before, reranked: reranked,
                                                    keeping: current.highlighted.map { $0 + 1 } ?? 0)
        }
        session = current
        guard current.candidates != before else { return nil }
        let shown = current.highlighted.map { current.showing(current.candidates[$0]) } ?? current
        return .suggest(marked: shown.text, selected: shown.selected, candidates: current.candidates,
                        replacingLength: nil)
    }

    private mutating func handleSuggestion(_ key: Key) -> Effect {
        guard var current = session, let suggester else { return .pass }
        if current.speller != nil {
            return handleSpelling(key, current, suggester)
        }
        func finish(_ text: String) -> String {
            session = nil
            let committed = DirectionMarks.marked(text)  // the fixed text keeps its reading order in the app too
            lastConversion = Conversion(latin: current.latin, converted: committed)  // ⌘Z and ⌥Tab still work
            return committed
        }
        if current.beforeSending {
            func backToLatin(_ edit: (inout String) -> Void) -> Effect {
                session = nil
                buffer = current.latin
                edit(&buffer)
                return .update(marked: buffer)
            }
            switch key {
            case .escape:
                return backToLatin { _ in }
            case .backspace:
                return backToLatin { if !$0.isEmpty { $0.removeLast() } }
            case .text(let character) where Int(character).map({ $0 < 1 || $0 > current.candidates.count }) ?? true:
                return backToLatin { $0 += character }
            default:
                break
            }
        }
        func take(_ chosen: String) -> Effect {
            if let span = current.span, span.text == chosen {
                current.words = current.showing(chosen).words
                return .commit(finish(current.text))
            }
            let parts = WordParts(current.words[current.index])
            if let latin = current.latinWord(current.index) {
                suggester.record(Correction(latin: WordParts(latin).core, chosen: chosen, rejected: parts.core,
                                            date: suggester.now()))
            }
            current.words[current.index] = parts.with(chosen)
            return .commit(finish(current.text))
        }
        switch key {
        case .text(let character):
            if let number = Int(character), number >= 1, number <= current.candidates.count {
                return take(current.candidates[number - 1])
            }
            let text = finish(current.text)
            if character == " " { return .commitAndPass(text) }
            buffer = character
            return .commitAndCompose(text, marked: buffer)
        case .arrowLeft, .arrowRight:
            // Arabic runs right to left: ← moves to the next word, → to the previous one. Every word with letters
            // can be selected (spelled with ⌥Tab when nothing is offered); numbers and emoji are skipped.
            let step = key == .arrowLeft ? 1 : -1
            var i = current.index + step
            while current.words.indices.contains(i) {
                if current.words[i].contains(where: \.isLetter) {
                    current.index = i
                    list(&current, suggester)
                    session = current
                    return .suggest(marked: current.text, selected: current.selected, candidates: current.candidates,
                                    replacingLength: nil)
                }
                i += step
            }
            return .consume
        case .arrowDown, .arrowUp:
            // Move through the spellings (round), shown in place of the word; Enter takes it, Esc restores it.
            let count = current.candidates.count
            var shown = current
            if count > 0 {
                let from = current.highlighted ?? (key == .arrowDown ? -1 : count)
                let highlighted = ((from + (key == .arrowDown ? 1 : -1)) % count + count) % count
                current.highlighted = highlighted
                session = current
                shown = current.showing(current.candidates[highlighted])
            }
            return .suggest(marked: shown.text, selected: shown.selected, candidates: current.candidates,
                            replacingLength: nil)
        case .escape:
            return .commit(finish(current.original))
        case .suggest:
            // ⌥Tab a second time: spell the selected word letter by letter.
            guard let spelling = suggester.spelling else { return .commit(finish(current.text)) }
            current.speller = Speller(spelling)
            session = current
            return spellingEffect(current)
        case .enter:
            if let highlighted = current.highlighted { return take(current.candidates[highlighted]) }
            return .commit(finish(current.text))
        case .undo, .convertSelection:
            return .commit(finish(current.text))
        case .backspace, .tab, .backtab, .other:
            return .commitAndPass(finish(current.text))
        }
    }

    /// Keys while a word is spelled: letters and digits spell, Tab/⇧Tab or ↓/↑ change the last letter, Enter takes
    /// the word (and records it), Esc or Backspace on an empty word go back to the suggestions.
    private mutating func handleSpelling(_ key: Key, _ start: SuggestionSession, _ suggester: Suggester) -> Effect {
        var current = start
        guard var speller = current.speller else { return .pass }
        func backToSuggestions() -> Effect {
            current.speller = nil
            session = current
            return .suggest(marked: current.text, selected: current.selected, candidates: current.candidates,
                            replacingLength: nil)
        }
        func finish(_ text: String) -> String {
            session = nil
            let committed = DirectionMarks.marked(text)
            lastConversion = Conversion(latin: current.latin, converted: committed)
            return committed
        }
        switch key {
        case .text(let character):
            guard speller.type(character) else { return .consume }
        case .tab, .arrowDown:
            speller.cycle(1)
        case .backtab, .arrowUp:
            speller.cycle(-1)
        case .backspace:
            if speller.isEmpty { return backToSuggestions() }
            speller.backspace()
        case .escape:
            return backToSuggestions()
        case .enter:
            guard !speller.arabic.isEmpty else { return backToSuggestions() }
            let parts = WordParts(current.words[current.index])
            if speller.arabic != parts.core, let latin = current.latinWord(current.index) {
                suggester.record(Correction(latin: WordParts(latin).core, chosen: speller.arabic, rejected: parts.core,
                                            date: suggester.now()))
            }
            current.words[current.index] = parts.with(speller.arabic)
            return .commit(finish(current.text))
        case .suggest, .arrowLeft, .arrowRight:
            break
        case .undo, .convertSelection:
            return .commit(finish(current.text))
        case .other:
            return .commitAndPass(finish(current.text))
        }
        current.speller = speller
        session = current
        return spellingEffect(current)
    }

    /// The text with the word being spelled in place of the selected word (the old word until a key is typed).
    private func spellingEffect(_ current: SuggestionSession) -> Effect {
        var shown = current
        if let speller = current.speller, !speller.isEmpty {
            shown.words[shown.index] = WordParts(shown.words[shown.index]).with(speller.arabic)
        }
        return .suggest(marked: shown.text, selected: shown.selected, candidates: current.speller?.labels ?? [],
                        replacingLength: nil)
    }

    /// Focus moved away while composing: return the Latin text so it is committed unchanged, never converted.
    /// While suggestions are shown, the converted text as it stands.
    public mutating func flush() -> String? {
        lastConversion = nil
        if let current = session {
            session = nil
            return DirectionMarks.marked(current.text)
        }
        return buffer.isEmpty ? nil : take()
    }

    /// Converts and remembers what is committed: with direction marks when it mixes Arabic and English, so ⌘Z and ↑
    /// after converting find exactly the text the app holds.
    private mutating func convertAndRemember(_ latin: String) -> String {
        let converted = DirectionMarks.marked(oneLineConversion(latin))
        lastConversion = Conversion(latin: latin, converted: converted)
        holdEnterUntil = now().addingTimeInterval(Self.minimumReadTime)  // from when the text appears, however slow
        return converted
    }

    /// The conversion of `latin` on one line. A line break inserted into a chat app can send the message, and
    /// sending is the person's second Enter alone (docs/THREAT_MODEL.md): whatever the converter returns, its line
    /// breaks become spaces. The engine already keeps only the model's first line; this holds for any converter.
    private func oneLineConversion(_ latin: String) -> String {
        let text = ready(latin) ?? convert(latin)
        guard text.contains(where: \.isNewline) else { return text }
        return String(text.map { $0.isNewline ? " " : $0 })
    }

    private mutating func take() -> String {
        defer { buffer = "" }
        return buffer
    }
}
