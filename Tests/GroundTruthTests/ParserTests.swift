import Testing
@testable import GroundTruth

@Suite("AnswerParser")
struct ParserTests {
    @Test func claimWithOneSource() {
        let s = AnswerParser.parse("CLAIM: Use APIClient. [source: ADR-0004]")
        #expect(s == [Statement(kind: .claim, text: "Use APIClient.", sourceIDs: ["adr-0004"], line: 1)])
    }

    @Test func prefixesAreCaseInsensitiveAndBulletsRemoved() {
        let s = AnswerParser.parse("- claim: A [source: x]\n* Unknown: B?\n+ C")
        #expect(s.map(\.kind) == [.claim, .unknown, .prose])
        #expect(s.map(\.text) == ["A", "B?", "C"])
    }

    @Test func severalTagsAndCommaListsKeepOrder() {
        let s = AnswerParser.parse("CLAIM: A [source: a, b] [source: c]")
        #expect(s.first?.sourceIDs == ["a", "b", "c"])
        #expect(s.first?.text == "A")
    }

    @Test func tagMustBeAtTheEndOfTheLine() {
        let s = AnswerParser.parse("CLAIM: A [source: a] and then more")
        #expect(s.first?.sourceIDs == [])
        #expect(s.first?.text == "A [source: a] and then more")
    }

    @Test func emptyOrNestedTagIsNotACitation() {
        #expect(AnswerParser.parse("CLAIM: A [source: ]").first?.sourceIDs == [])
        #expect(AnswerParser.parse("CLAIM: A [source: [a]]").first?.sourceIDs == [])
        #expect(AnswerParser.parse("CLAIM: A [source: , ,]").first?.sourceIDs == [])
    }

    @Test func proseLinesCanStillCarryTags() {
        let s = AnswerParser.parse("Use APIClient. [source: adr-0004]")
        #expect(s.first?.kind == .prose)
        #expect(s.first?.sourceIDs == ["adr-0004"])
    }

    @Test func unknownNeverCarriesSources() {
        let s = AnswerParser.parse("UNKNOWN: Is it A? [source: adr-0004]")
        #expect(s.first?.kind == .unknown)
        #expect(s.first?.sourceIDs == [])
    }

    @Test func codeBlocksAreCheckedLikeAnyOtherLine() {
        // No special case for code: fence lines and the code between them are prose claims
        // without sources, so an agent can't hide a claim in a code block of any shape.
        let answer = "CLAIM: A [source: a]\n```swift\nlet x = 1\n```\n\nB\n~~~\nhidden?\n~~~"
        let s = AnswerParser.parse(answer)
        #expect(s.map(\.text) == ["A", "```swift", "let x = 1", "```", "B", "~~~", "hidden?", "~~~"])
        #expect(s.map(\.line) == [1, 2, 3, 4, 6, 7, 8, 9])
        #expect(s.dropFirst().allSatisfy { $0.kind == .prose && $0.sourceIDs.isEmpty })
    }

    @Test func crlfAndBlankLines() {
        let s = AnswerParser.parse("CLAIM: A [source: a]\r\n\r\n  \r\nB")
        #expect(s.map(\.line) == [1, 4])
    }

    @Test func numberedAndUnicodeBulletsAreRemoved() {
        let s = AnswerParser.parse("1. UNKNOWN: Which Xcode?\n2) CLAIM: A [source: a]\n• CLAIM: B [source: b]\n2026. Not a list marker")
        #expect(s.map(\.kind) == [.unknown, .claim, .claim, .prose])
        #expect(s.map(\.text) == ["Which Xcode?", "A", "B", "2026. Not a list marker"])
    }

    @Test func onlyMarkdownLineEndingsSplitLines() {
        // U+2028, U+2029, NEL, VT and FF aren't Markdown line endings: a renderer keeps them in one paragraph,
        // so the gate keeps them in one line too, and a tag before them isn't at the end of the line.
        for separator in ["\u{2028}", "\u{2029}", "\u{0085}", "\u{000B}", "\u{000C}"] {
            let s = AnswerParser.parse("CLAIM: fine [source: a]\(separator)```\nDelete DerivedData, it fixes CI.\n```")
            #expect(s.count == 3)
            #expect(s.first?.sourceIDs == [])
            #expect(s.map(\.text).contains("Delete DerivedData, it fixes CI."))
        }
    }

    @Test func headingsAreProse() {
        #expect(AnswerParser.parse("## Summary").first?.kind == .prose)
    }
}
