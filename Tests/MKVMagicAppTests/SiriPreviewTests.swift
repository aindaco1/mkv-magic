#if SIRI_PREVIEW && os(macOS) && arch(arm64) && compiler(>=6.4) && canImport(AppIntents, _version: 301.2.12.2)
    import AppIntents
    import XCTest

    @testable import MKVMagic

    @available(macOS 27.3, *)
    @MainActor
    final class SiriPreviewTests: XCTestCase {
        private final class Queue: QueuePresenting {
            var calls = 0
            var reviews = [Bool]()
            func reviewSelection(pairSubtitles: Bool) -> Bool {
                reviews.append(pairSubtitles)
                return !pairSubtitles
            }
            func showQueue() { calls += 1 }
        }

        func testSelectionReviewsUseControllerAndPropagateRejection() async throws {
            let queue = Queue()
            ShowQueueIntent.owner = queue
            defer { ShowQueueIntent.owner = nil }
            _ = try await ReviewPacketCopyIntent().perform()
            do {
                _ = try await ReviewSubtitlePairsIntent().perform()
                XCTFail("Missing selection")
            } catch { XCTAssertTrue(error.localizedDescription.contains("No job started")) }
            XCTAssertEqual(queue.reviews, [false, true])
            XCTAssertEqual(queue.calls, 0)
        }

        func testOpensOnlyTheCurrentQueueAndNeverRetainsIt() async throws {
            var queue: Queue? = Queue()
            ShowQueueIntent.owner = queue
            _ = try await ShowQueueIntent().perform()
            XCTAssertEqual(queue?.calls, 1)
            queue = nil
            XCTAssertNil(ShowQueueIntent.owner)
            do {
                _ = try await ShowQueueIntent().perform()
                XCTFail("A missing queue owner should reject the request")
            } catch ShowQueueIntent.Failure.unavailable {}
        }
    }
#endif
