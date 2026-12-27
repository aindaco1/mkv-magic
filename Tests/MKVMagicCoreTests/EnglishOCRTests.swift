import XCTest

@testable import MKVMagicCore

final class EnglishOCRTests: XCTestCase {
    func testAutomaticallyCorrectsUniqueGlyphWordsAndPronounContractions() {
        let review = EnglishOCRCorrectionPolicy().review(
            "l'm sure y0u said HE11O, and 1’ll go."
        )

        XCTAssertEqual(review.corrections.map(\.confidence), [.high, .high, .high, .high])
        XCTAssertEqual(
            review.automaticallyCorrectedText,
            "I'm sure you said HELLO, and I’ll go."
        )
        XCTAssertEqual(review.fullySuggestedText, review.automaticallyCorrectedText)
    }

    func testLetterOnlyConfusionsRequireReviewAndPreserveCase() {
        let review = EnglishOCRCorrectionPolicy().review(
            "Tbe modem world is otber than this."
        )

        XCTAssertTrue(review.corrections.allSatisfy { $0.confidence == .reviewRequired })
        XCTAssertEqual(review.automaticallyCorrectedText, review.originalText)
        XCTAssertEqual(review.fullySuggestedText, "The modern world is other than this.")
    }

    func testProtectsMarkupOverridesURLsAndEmailAddresses() {
        let input = #"<i>y0u</i> {\fnHE11O} y0u https://example.test/y0u person+y0u@example.test"#
        let review = EnglishOCRCorrectionPolicy().review(input)

        XCTAssertEqual(
            review.automaticallyCorrectedText,
            #"<i>you</i> {\fnHE11O} you https://example.test/y0u person+y0u@example.test"#
        )
        XCTAssertEqual(review.corrections.map(\.before), ["y0u", "y0u"])
    }

    func testScansManyProtectedRegionsWithoutLosingUnprotectedCorrections() {
        let input = Array(repeating: "<i>HE11O</i> y0u", count: 5_000)
            .joined(separator: " ")

        let review = EnglishOCRCorrectionPolicy().review(input)

        XCTAssertEqual(review.corrections.count, 10_000)
        XCTAssertEqual(Set(review.corrections.map(\.before)), ["HE11O", "y0u"])
        XCTAssertEqual(Set(review.corrections.map(\.after)), ["HELLO", "you"])
        XCTAssertTrue(review.automaticallyCorrectedText.hasPrefix("<i>HELLO</i> you"))
        XCTAssertTrue(review.automaticallyCorrectedText.hasSuffix("<i>HELLO</i> you"))
    }

    func testLeavesOrdinaryWordsNamesNumbersAndAmbiguousGlyphsUnchanged() {
        let input = "Model 3, room 101, modem, Alonso, R2-D2, and | are unchanged."
        let review = EnglishOCRCorrectionPolicy().review(input)

        XCTAssertEqual(review.automaticallyCorrectedText, input)
        XCTAssertEqual(
            review.fullySuggestedText,
            input.replacingOccurrences(of: "modem", with: "modern")
        )
    }

    func testFilenamePolicySkipsExplicitNonEnglishSuffixesWithoutMistakingTitles() {
        XCTAssertFalse(
            EnglishSubtitleFilenamePolicy.shouldApplyOCRRules(
                to: URL(fileURLWithPath: "/Media/Movie.fr.srt")
            )
        )
        XCTAssertFalse(
            EnglishSubtitleFilenamePolicy.shouldApplyOCRRules(
                to: URL(fileURLWithPath: "/Media/Movie.pt-BR.ass")
            )
        )
        XCTAssertFalse(
            EnglishSubtitleFilenamePolicy.shouldApplyOCRRules(
                to: URL(fileURLWithPath: "/Media/Movie.fr-FR.forced.srt")
            )
        )
        XCTAssertFalse(
            EnglishSubtitleFilenamePolicy.shouldApplyOCRRules(
                to: URL(fileURLWithPath: "/Media/Movie.zh-Hans.sdh.ass")
            )
        )
        XCTAssertTrue(
            EnglishSubtitleFilenamePolicy.shouldApplyOCRRules(
                to: URL(fileURLWithPath: "/Media/The French Dispatch.srt")
            )
        )
        XCTAssertTrue(
            EnglishSubtitleFilenamePolicy.shouldApplyOCRRules(
                to: URL(fileURLWithPath: "/Media/Movie.en.forced.ssa")
            )
        )
    }

    func testBoundedEnglishPhrases() {
        for (input, expected) in [
            ("AII of us are here.", "All of us are here."),
            ("A|| of you, listen.", "All of you, listen."),
            ("- AII OF THEM LEFT.", "- ALL OF THEM LEFT."),
            ("AII right, I will.", "All right, I will."),
            (#"A\\ of us."#, "All of us."), ("we are a|| here", "we are all here"),
            ("WeII, I think so.", "Well, I think so."), ("I'II be there.", "I'll be there."),
            ("We’II see.", "We’ll see."), ("CouId you help?", "Could you help?"),
            ("WouId you like tea?", "Would you like tea?"),
            ("<i>AII of us</i>", "<i>All of us</i>"),
            ("The modem works. I saw y0u.", "The modem works. I saw you."),
        ] {
            let output = EnglishOCRCorrectionPolicy().review(input).automaticallyCorrectedText
            XCTAssertEqual(output, expected, input)
            XCTAssertEqual(
                EnglishOCRCorrectionPolicy().review(output).automaticallyCorrectedText, output)
        }
    }

    func testProtectedDialogueAndAmbiguousTokens() {
        for input in [
            "AII", "A||!", "A11 of us.", "A|| of Us", "Act II, AI, ill, Ill, 1", "A|| B", "A||B",
            "A || B", "A||-12", "A||.txt",
            "Room A11, aisle 4m.", #"A\\\\ of you."#, #"A\ of you."#, "Type <i>AII of us</i>",
            "A<i>II</i> of you",
            #"C:\A11\HE11O.txt"#, "@HE11O #HE11O", "HE11O.txt", "[HE11O]", "♪ y0u ♪",
            "HE11O: Wait.",
            "The code is HE11O.", "Read HE11O aloud.", "He said “HE11O”.", "HE11O-12", "Tbe modem",
            "$4m", "AI, COUID, WeII", "1|1|1|1|1|1|1|1|1|1|", "A|| of us12", "HE11O@example.org",
        ] {
            XCTAssertEqual(
                EnglishOCRCorrectionPolicy().review(input).automaticallyCorrectedText, input)
        }
    }
}
