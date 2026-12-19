#if SIRI_PREVIEW && os(macOS) && arch(arm64) && compiler(>=6.4) && canImport(AppIntents, _version: 301.2.12.2)
    import AppIntents

    @available(macOS 27.3, *)
    @MainActor
    protocol QueuePresenting: AnyObject {
        func showQueue()
        func reviewSelection(pairSubtitles: Bool) -> Bool
    }

    @available(macOS 27.3, *)
    extension MainViewController: QueuePresenting {}

    @available(macOS 27.3, *)
    @AppIntent(.tool)
    struct ShowQueueIntent: AppIntent {
        static let title: LocalizedStringResource = "Open MKV Magic Queue"
        static let description = IntentDescription(
            "Show the queue window without changing any jobs.")
        static var supportedModes: IntentModes { .foreground }
        @MainActor static weak var owner: (any QueuePresenting)?

        enum Failure: LocalizedError {
            case unavailable
            var errorDescription: String? {
                "Open MKV Magic and try again. No queue settings changed."
            }
        }

        @MainActor
        func perform() async throws -> some IntentResult {
            guard let owner = Self.owner else { throw Failure.unavailable }
            try Task.checkCancellation()
            owner.showQueue()
            return .result()
        }
    }

    @available(macOS 27.3, *)
    @AppIntent(.tool)
    struct ReviewSubtitlePairsIntent: AppIntent {
        static let title: LocalizedStringResource = "Review Episode and Subtitle Matches"
        static let description = IntentDescription(
            "Open the batch remux review for selected videos and subtitle files. Check ambiguous matches before queuing any jobs."
        )
        static var supportedModes: IntentModes { .foreground }
        static var authenticationPolicy: IntentAuthenticationPolicy {
            .requiresLocalDeviceAuthentication
        }
        @MainActor func perform() async throws -> some IntentResult {
            try Task.checkCancellation()
            guard ShowQueueIntent.owner?.reviewSelection(pairSubtitles: true) == true else {
                throw SelectionFailure.missing
            }
            return .result()
        }
    }

    @available(macOS 27.3, *)
    @AppIntent(.tool)
    struct ReviewPacketCopyIntent: AppIntent {
        static let title: LocalizedStringResource = "Review Packet Copy Options"
        static let description = IntentDescription(
            "Show which selected videos are candidates for packet-copy MKV remux without re-encoding."
        )
        static var supportedModes: IntentModes { .foreground }
        static var authenticationPolicy: IntentAuthenticationPolicy {
            .requiresLocalDeviceAuthentication
        }
        @MainActor func perform() async throws -> some IntentResult {
            try Task.checkCancellation()
            guard ShowQueueIntent.owner?.reviewSelection(pairSubtitles: false) == true else {
                throw SelectionFailure.missing
            }
            return .result()
        }
    }

    @available(macOS 27.3, *)
    private enum SelectionFailure: LocalizedError {
        case missing
        var errorDescription: String? {
            "Finish any open review and select compatible files in MKV Magic. Include subtitles for pairing. No job started."
        }
    }
#endif
