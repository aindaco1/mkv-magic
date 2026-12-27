import Foundation
import XCTest

@testable import MKVMagicCore

final class SubRipTests: XCTestCase {
    func testDecodesUTF8BOMAndNormalizesStructureWithoutChangingTimingOrSettings() throws {
        let text =
            "\u{FEFF}7\r\n00:00:01.2 --> 00:00:03,450 X1:10 X2:20\r\n Hello  \r\n\r\n"
            + "9\r\n00:00:04,000 --> 00:00:05,000\r\nWorld\r\n"
        let data = Data(text.utf8)

        let decoded = try SubtitleTextDecoder().decode(data)
        let result = try SubRipCodec().parse(decoded)

        XCTAssertEqual(decoded.encoding, .utf8WithBOM)
        XCTAssertEqual(
            result.diagnostics,
            [
                .removedByteOrderMark,
                .normalizedLineEndings,
                .normalizedSequenceNumbers,
                .normalizedTimestampSeparator,
            ]
        )
        XCTAssertEqual(result.document.cues[0].start.milliseconds, 1_200)
        XCTAssertEqual(result.document.cues[0].end.milliseconds, 3_450)
        XCTAssertEqual(result.document.cues[0].settings, "X1:10 X2:20")
        XCTAssertEqual(
            SubRipCodec().serialize(result.document),
            "1\n00:00:01,200 --> 00:00:03,450 X1:10 X2:20\n Hello  \n\n"
                + "2\n00:00:04,000 --> 00:00:05,000\nWorld\n"
        )
    }

    func testDecodesWindows1252Fallback() throws {
        let bytes = Data([
            0x31, 0x0A,
            0x30, 0x30, 0x3A, 0x30, 0x30, 0x3A, 0x30, 0x30, 0x2C, 0x30, 0x30, 0x30,
            0x20, 0x2D, 0x2D, 0x3E, 0x20,
            0x30, 0x30, 0x3A, 0x30, 0x30, 0x3A, 0x30, 0x31, 0x2C, 0x30, 0x30, 0x30,
            0x0A, 0x93, 0x48, 0x69, 0x94, 0x0A,
        ])

        let decoded = try SubtitleTextDecoder().decode(bytes)

        XCTAssertEqual(decoded.encoding, .windows1252)
        XCTAssertEqual(try SubRipCodec().parse(decoded).document.cues[0].lines, ["“Hi”"])
    }

    func testRejectsMalformedAndBackwardsTimings() throws {
        let malformed = DecodedSubtitleText(
            text: "1\nnot timing\nText\n",
            encoding: .utf8
        )
        XCTAssertThrowsError(try SubRipCodec().parse(malformed)) {
            XCTAssertEqual($0 as? SubRipParseError, .invalidTimestamp(block: 1))
        }

        let backwards = DecodedSubtitleText(
            text: "1\n00:00:02,000 --> 00:00:01,000\nText\n",
            encoding: .utf8
        )
        XCTAssertThrowsError(try SubRipCodec().parse(backwards)) {
            XCTAssertEqual($0 as? SubRipParseError, .nonIncreasingTime(block: 1))
        }

        let overflowing = DecodedSubtitleText(
            text:
                "1\n2562047788015216:00:00,000 --> 2562047788015216:00:00,001\nText\n",
            encoding: .utf8
        )
        XCTAssertThrowsError(try SubRipCodec().parse(overflowing)) {
            XCTAssertEqual($0 as? SubRipParseError, .invalidTimestamp(block: 1))
        }
    }

    func testCleanupRemovesOnlyKnownWholeAdBlocksAndTrimsWhitespace() throws {
        let source = DecodedSubtitleText(
            text:
                "1\n00:00:00,000 --> 00:00:01,000\nOfficial YIFY movies site:\nYTS.MX\n\n"
                + "2\n00:00:01,000 --> 00:00:02,000\n  Dialogue here  \n\n"
                + "3\n00:00:02,000 --> 00:00:03,000\nA character downloaded from school\n",
            encoding: .utf8
        )
        let document = try SubRipCodec().parse(source).document

        let preview = SubtitleCleanupPolicy().preview(document)

        XCTAssertEqual(preview.cleaned.cues.map(\.id), [1, 2])
        XCTAssertEqual(preview.cleaned.cues[0].lines, ["Dialogue here"])
        XCTAssertEqual(
            preview.changes.map(\.reasons),
            [[.ytsAdvertisement], [.accidentalWhitespace]]
        )
        XCTAssertEqual(
            preview.document(restoringCueIDs: [0]).cues.map(\.id),
            [0, 1, 2]
        )
        XCTAssertEqual(
            preview.document(restoringCueIDs: [1]).cues[0].lines,
            ["  Dialogue here  "]
        )
    }

    func testMultilineDownloadedFromPatternMatchesAcrossLines() throws {
        let source = DecodedSubtitleText(
            text: "1\n00:00:00,000 --> 00:00:01,000\nDownloaded from\nYTS.BZ\n",
            encoding: .utf8
        )
        let document = try SubRipCodec().parse(source).document

        XCTAssertTrue(SubtitleCleanupPolicy().preview(document).cleaned.cues.isEmpty)
    }

    func testCleanupSeparatesAutomaticOCRFixesFromReviewOnlySpellingSuggestions() throws {
        let source = DecodedSubtitleText(
            text:
                "1\n00:00:00,000 --> 00:00:01,000\ny0u said HE11O\n\n"
                + "2\n00:00:01,000 --> 00:00:02,000\nTbe modem world\n",
            encoding: .utf8
        )
        let document = try SubRipCodec().parse(source).document

        let preview = SubtitleCleanupPolicy().preview(document)

        XCTAssertEqual(
            preview.changes.map(\.reasons), [[.ocrHighConfidence], [.spellingSuggestion]])
        XCTAssertEqual(preview.cleaned.cues[0].lines, ["you said HELLO"])
        XCTAssertEqual(preview.cleaned.cues[1].lines, ["The modern world"])
        XCTAssertEqual(
            preview.document(restoringCueIDs: [1]).cues.map(\.lines),
            [["you said HELLO"], ["Tbe modem world"]]
        )
    }

    func testCleanupCanDisableEnglishOCRWithoutDisablingOtherRules() throws {
        let document = try SubRipCodec().parse(
            DecodedSubtitleText(
                text: "1\n00:00:00,000 --> 00:00:01,000\n y0u \n",
                encoding: .utf8
            )
        ).document

        let preview = SubtitleCleanupPolicy(appliesEnglishOCRRules: false).preview(document)

        XCTAssertEqual(preview.changes.map(\.reasons), [[.accidentalWhitespace]])
        XCTAssertEqual(preview.cleaned.cues[0].lines, ["y0u"])
    }

    func testEntireCreditOnlyAndNoHiddenDialogue() throws {
        let kept = [
            "{Stay here.} Downloaded from YTS.MX", "Downloaded from YTS.MXYZ",
            "Downloaded from notyts.mx", "Downloaded from YTS.MX/spoken",
            "Downloaded from YTS.MX\nStay with me.", "- Downloaded from YTS.MX",
            "\"Downloaded from YTS.MX\"", "A: Downloaded from YTS.MX",
            "Downloaded from YTS.MX\nDownloaded from YTS.MX", "Downloaded from YTS.MX?x",
        ]
        for text in kept + [
            "Downloaded from\nYTS.MX", "Official YIFY movies site: https://www.yts.lt/",
        ] {
            let source = DecodedSubtitleText(
                text: "1\n00:00:01,000 --> 00:00:02,000\n\(text)\n", encoding: .utf8)
            let input = try SubRipCodec().parse(source).document
            let output = SubtitleCleanupPolicy().preview(input).cleaned
            XCTAssertEqual(output.cues.count, kept.contains(text) ? 1 : 0, text)
            if kept.contains(text) { XCTAssertEqual(input, output) }
        }
    }

    func testRejectsMissingSeparatorButKeepsLiteralArrow() throws {
        let prefix = "1\n00:00:01,000 --> 00:00:02,000\nWait.\n"
        for index in ["", "2\n"] {
            XCTAssertThrowsError(
                try SubRipCodec().parse(
                    DecodedSubtitleText(
                        text: prefix + index + "00:00:02,000 --> 00:00:03,000\nHello\n",
                        encoding: .utf8))
            ) {
                XCTAssertEqual($0 as? SubRipParseError, .malformedBlock(block: 1))
            }
        }
        let ok = try SubRipCodec().parse(
            DecodedSubtitleText(
                text: prefix + "2\nGo --> there.\n", encoding: .utf8))
        XCTAssertEqual(ok.document.cues.first?.lines, ["Wait.", "2", "Go --> there."])
    }

    func testRejectsMixedEncodingAndControls() throws {
        for bytes in [
            Data("café".utf8) + Data([0x20, 0xEB]), Data([0xFF, 0xFE, 0x41]),
            Data([0xEF, 0xBB, 0xBF, 0xFF]), Data([1, 65]), Data([0xC2, 0x81]),
        ] {
            XCTAssertThrowsError(try SubtitleTextDecoder().decode(bytes), "\(Array(bytes))")
        }
        XCTAssertEqual(try SubtitleTextDecoder().decode(Data([0x5A, 0x6F, 0xEB])).text, "Zoë")
    }

    func testHistoricalAndCurrentWholeCreditHosts() {
        for host in [
            "yify-torrents.com", "yts.re", "yts.to", "yts.ag", "yts.am", "yts.lt", "yts.mx",
            "yts.bz", "yts.gg", "yts.pw",
        ] {
            let credit = "Downloaded from " + host.uppercased()
            for format in [SubtitleDialogue.Format.subRip, .webVTT, .advanced] {
                XCTAssertTrue(SubtitleDialogue.isAdvertisement([credit], format: format))
                XCTAssertTrue(
                    SubtitleDialogue.isAdvertisement(
                        ["Official YIFY movies site: https://www.\(host)/"], format: format))
                for other in [
                    host, credit + ".example", credit + "x", credit + "/movie", "I read " + credit,
                    credit + " Stay.", "Downloaded from x." + host, "“" + credit + "”",
                    "- " + credit,
                ] {
                    XCTAssertFalse(SubtitleDialogue.isAdvertisement([other], format: format), other)
                }
            }
        }
    }

    func testAuditRejectsDamagedTurnsWithIdenticalNumbersAndTimes() throws {
        let row = "7\n00:00:01,000 --> 00:00:02,000\n"
        let text = row + "- <i>y0u</i>\n- Yes.\n\n" + row + "Again.\n"
        let input = try SubRipCodec().parse(DecodedSubtitleText(text: text, encoding: .utf8))
            .document
        let preview = SubtitleCleanupPolicy().preview(input)
        XCTAssertTrue(preview.validates(preview.cleaned, restoringCueIDs: []))
        XCTAssertTrue(preview.validates(input, restoringCueIDs: [0]))
        let cues = preview.cleaned.cues
        let one = cues[0]
        func valid(_ result: [SubRipCue]) -> Bool {
            preview.validates(SubRipDocument(cues: result), restoringCueIDs: [])
        }
        XCTAssertFalse(valid([cues[1], one]))
        XCTAssertFalse(valid([one]))
        for lines in [["- <i>you</i>"], ["- <b>you</b>", "- Yes."], ["- <i>you</i>", ""]] {
            XCTAssertFalse(
                valid([
                    SubRipCue(
                        id: one.id, originalSequenceNumber: one.originalSequenceNumber,
                        start: one.start, end: one.end, lines: lines), cues[1],
                ]))
        }
    }

    func testCompositionAndWrappedLiteralBoundaries() {
        let text = "🙂 Jose\u{301} saw y0u. Jose. ☀️"
        let result = SubtitleDialogue.clean([text], format: .subRip, english: true)
        XCTAssertEqual(Data(result.lines[0].utf8), Data("🙂 José saw you. Jose. ☀️".utf8))
        let decomposed = "Jose\u{301}"
        let only = SubtitleDialogue.clean([decomposed], format: .subRip, english: true)
        XCTAssertEqual(only.reasons, [.canonicalComposition])
        XCTAssertEqual(Data(only.lines[0].utf8), Data("José".utf8))
        let web = SubtitleDialogue.clean([decomposed], format: .webVTT, english: true)
        XCTAssertEqual(Data(web.lines[0].utf8), Data(decomposed.utf8))
        let wrapped = ["The access code is", "AII of you."]
        XCTAssertEqual(
            SubtitleDialogue.clean(wrapped, format: .subRip, english: true).lines, wrapped)
        let hardSpace = [#"Say\hAII of you."#]
        XCTAssertEqual(
            SubtitleDialogue.clean(hardSpace, format: .advanced, english: true).lines, hardSpace)
    }
}
