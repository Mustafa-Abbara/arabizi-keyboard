import Testing
@testable import ArabiziCore

let checks = OutputChecks()

func check(_ input: String, _ output: String) -> Result<String, OutputChecks.Failure> {
    checks.check(output, for: ProtectedSpans.protect(input))
}

@Test(arguments: [
    ("kifak, shu 3am ta3mel?", "كيفك، شو عم تعمل؟", "كيفك، شو عم تعمل؟"),
    ("b3at 100$ 3a www.x.com 😂", "بعت ⟦0⟧ ع ⟦1⟧ 😂", "بعت 100$ ع www.x.com 😂"),  // spans put back
    ("el meeting ba3d shway", "ال meeting بعد شوي", "ال meeting بعد شوي"),  // English kept from the input
    ("bel LAU", "بال lau", "بال lau"),  // case does not matter
    ("w el bet", "والبيت", "والبيت"),  // 3 words to 1: allowed by the slack
    ("kifak", "\n كيفك \n", "كيفك"),  // surrounding whitespace dropped
])
func goodAnswersPass(input: String, output: String, result: String) {
    #expect(check(input, output) == .success(result))
}

@Test func emptyAnswerFails() {
    #expect(check("kifak", "  \n") == .failure(.empty))
}

@Test(arguments: ["بعت", "بعت ⟦0⟧ ⟦0⟧", "بعت ⟦1⟧", "بعت ⟦0⟧ ⟧"])
func placeholderMistakesFail(output: String) {
    #expect(check("b3at 100$", output) == .failure(.placeholders))
}

@Test func latinNotInTheInputFails() {
    #expect(check("kifak", "كيفك how are you") == .failure(.newLatin(["how", "are", "you"])))
    #expect(check("el meeting", "الmeeting") == .failure(.newLatin(["الmeeting"])))  // glued to Arabic
    #expect(check("shu 3am ta3mel", "شو 3am تaعمل") == .failure(.newLatin(["تaعمل"])))  // half converted
}

@Test func otherScriptsFail() {
    #expect(check("baddi hayda lmodel", "بدي هيدا الم模型") == .failure(.otherScript))  // Chinese mid-word
    #expect(check("w kaasaye shay", "وكасاية شاي") == .failure(.otherScript))  // Cyrillic letters
    #expect(check("ana w 张伟 ra7na", "انا و 张伟 رحنا") == .success("انا و 张伟 رحنا"))  // typed: kept
}

// Security (docs/THREAT_MODEL.md, "Security tests"): an answer may not add a number or hide text.

@Test(arguments: [
    ("b3atlak l masari", "بعتلك المصاري 500"),  // an amount added
    ("b3atlak l masari", "بعتلك المصاري ٥٠٠"),  // the same in Arabic-Indic digits
    ("nlte2e bokra", "نلتقي بكرا الساعة 9"),  // a time added
    ("b3atlak 100$", "بعتلك ⟦0⟧0"),  // a digit glued to the typed amount: 1000$
])
func aNumberThatWasNotTypedFails(input: String, output: String) {
    #expect(check(input, output) == .failure(.newNumber))
}

@Test(arguments: [
    ("b3atlak 100$ hala2", "بعتلك ⟦0⟧ هلق", "بعتلك 100$ هلق"),  // the typed amount, as typed
    ("3ande ps5 jdide", "عندي ps5 جديدة", "عندي ps5 جديدة"),  // a typed word that holds a digit
    ("nlte2e 3al 9", "نلتقي عال ⟦0⟧", "نلتقي عال 9"),
])
func typedNumbersPass(input: String, output: String, result: String) {
    #expect(check(input, output) == .success(result))
}

@Test(arguments: [
    "كيفك \u{202E}كلامك",  // right-to-left override: the rest would show reversed
    "كي\u{200B}فك",  // zero-width space inside a word
    "\u{2066}كيفك\u{2069}",  // an isolate
    "كيفك\u{FEFF}",  // zero-width no-break space
])
func anInvisibleFormattingCharacterFails(output: String) {
    #expect(check("kifak", output) == .failure(.controlCharacter))
}

@Test func emojiJoinersAreNotFormattingCharacters() {
    #expect(check("ahla 👨‍👩‍👧", "اهلا 👨‍👩‍👧") == .success("اهلا 👨‍👩‍👧"))  // the family emoji is joined by U+200D
}

@Test func wrongLengthFails() {
    let long = "ana ktir ta3ban lyom w bade nem bakkir la2an bokra 3ande sh8l"  // 12 words
    #expect(check(long, "تعبان") == .failure(.wordCount(output: 1, input: 12)))
    #expect(check("kifak ya", "كيفك يا حبيبي شو عم تعمل اليوم بالبيت") == .failure(.wordCount(output: 8, input: 2)))
    #expect(check("kifak ya", "كيفك يا حبيبي شو عم") == .success("كيفك يا حبيبي شو عم"))  // 2 × 2 + 1 = 5 is the most
}

@Test func anEnglishWordGluedToAnArabiziPrefixCountsAsTyped() {
    let typed: Set<String> = ["shefet", "lvideo", "3alfacebook", "salon"]
    #expect(OutputChecks.isInputWord("video", typed) && OutputChecks.isInputWord("Facebook", typed))
    #expect(!OutputChecks.isInputWord("alon", typed))  // "s" is not a prefix: salon is one word
    // A short leftover counts only when the training data keeps it in Latin: btv -> tv, but 3ajen is not 3a + jen.
    #expect(OutputChecks.isInputWord("tv", ["btv"], keptLatin: ["tv"]) && !OutputChecks.isInputWord("tv", ["btv"]))
    #expect(!OutputChecks.isInputWord("Jen", ["3ajen"], keptLatin: ["tv"]))
    let checks = OutputChecks()
    #expect(checks.check("شفت ال video", for: ProtectedSpans.protect("shefet lvideo")) == .success("شفت ال video"))
}

@Test func emojiMustComeBackAsTyped() {
    let checks = OutputChecks()
    let input = ProtectedSpans.protect("hahaha 😂😂 tamem 👍🏽")
    #expect(checks.check("ههه 😂😂 تمام 👍🏽", for: input) == .success("ههه 😂😂 تمام 👍🏽"))
    #expect(checks.check("ههه 😂 تمام 👍🏽", for: input) == .failure(.emoji))  // one lost
    #expect(checks.check("ههه 😂😂 تمام 👍", for: input) == .failure(.emoji))  // skin tone dropped
}
