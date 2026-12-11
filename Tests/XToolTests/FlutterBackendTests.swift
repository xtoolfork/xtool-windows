import Testing
@testable import XToolSupport

struct FlutterBackendTests {
    @Test func findsTheBackendActionOfFlutterScripts() {
        #expect(FlutterBackendCommand.backendAction(
            in: #"/bin/sh "$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh" build"#
        ) == "build")
        #expect(FlutterBackendCommand.backendAction(
            in: #"/bin/sh "$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh" embed_and_thin"#
        ) == "embed_and_thin")
        #expect(FlutterBackendCommand.backendAction(in: "\"${PODS_ROOT}/Target Support Files/Pods.sh\"") == nil)
    }
}
