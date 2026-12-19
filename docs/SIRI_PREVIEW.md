# Siri developer preview

MKV Magic delegates Open Queue to the current window controller. It never starts or edits a job. A missing owner rejects the request. Keep the existing Universal release build and verify both architectures before distribution.

Select files in the front window. “Review episode and subtitle matches in
MKV Magic” starts the existing batch review with selected compatible videos
and SRT, ASS or SSA sidecars. Match confirmation and job submission stay
manual. “Which files can MKV Magic remux without re-encoding?” groups the
selection using the MKV remux planner. It makes no claims about other
operations, preservation of HDR metadata or uninspected streams. Names
appear only inside the app. Both requests require an idle interface with
no pending edit or sheet.

Each new action lives in the app target. It requires an Apple silicon Mac,
the preview compilation flag and the 27.3 App Intents SDK. The whole
declaration is available from macOS 27.3. The app still targets macOS 13.0.
Normal builds omit these actions. This change leaves release assembly, updater,
permissions and the pinned Platform revision alone.

## Development check

Set `PLATFORM` to a local Platform checkout containing the Siri test tools.
Run from the repository root on macOS 27.3 with Xcode 27.3 or later.

```sh
swift test --package-path . --scratch-path "$(mktemp -d)" --disable-automatic-resolution -Xswiftc -DSIRI_PREVIEW --filter SiriPreviewTests
node "$PLATFORM/scripts/check-swiftpm-siri.mjs" . MKVMagic MKVMagic 13.0 ShowQueueIntent ReviewSubtitlePairsIntent ReviewPacketCopyIntent
```

The probe builds the Swift executable and extracts the metadata in a fresh
temporary directory. It checks the tool identifier, macOS 27.3 availability
and the binary minimum. This does not assemble or install a complete app.
For a live test, include the source in the development app target using
Platform's `SiriPreview.xcconfig`. Use the app's own resources and entitlements,
check the embedded profile, and test on a dedicated Mac with fictional data.
Keep the flag off for ordinary builds and to roll back.
