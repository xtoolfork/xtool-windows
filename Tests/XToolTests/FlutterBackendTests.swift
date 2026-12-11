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

    @Test func modeMapsToEngineArtifactAndBundleFlag() {
        #expect(FlutterBackend.Mode.debug.engineArtifact == "ios")
        #expect(FlutterBackend.Mode.profile.engineArtifact == "ios-profile")
        #expect(FlutterBackend.Mode.release.engineArtifact == "ios-release")
        #expect(FlutterBackend.Mode.debug.bundleFlag == "--debug")
        #expect(FlutterBackend.Mode.profile.bundleFlag == "--profile")
        #expect(FlutterBackend.Mode.release.bundleFlag == "--release")
    }

    @Test func readsTheBuildModeFromTheEnvironment() throws {
        func mode(_ environment: [String: String]) throws -> FlutterBackend.Mode {
            try FlutterBackend(environment: environment.merging(
                ["FLUTTER_ROOT": "/flutter", "FLUTTER_APPLICATION_PATH": "/app"]
            ) { current, _ in current }).mode
        }
        #expect(try mode(["FLUTTER_BUILD_MODE": "release"]) == .release)
        #expect(try mode(["FLUTTER_BUILD_MODE": "Profile"]) == .profile)
        // Falls back to CONFIGURATION (Xcode passes e.g. "Debug-iphoneos").
        #expect(try mode(["CONFIGURATION": "Release-iphoneos"]) == .release)
        #expect(try mode([:]) == .debug)
    }
}
