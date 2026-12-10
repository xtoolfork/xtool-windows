import XCLIUtils
import ArgumentParser
import XUtils
import Dependencies
#if os(Windows)
import ucrt
#endif

struct DevBSPCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "build-server",
        abstract: "Run build server",
    )

    @Option
    var triple: String?

    @Option(help: "Xcode scheme to build (overrides xtool.yml)")
    var scheme: String?

    func run() async throws {
        #if os(Windows)
        // The C runtime opens stdout in text mode and writes "\n" as "\r\n", which breaks the
        // `Content-Length: N\r\n\r\n` framing of every message.
        _ = _setmode(1, _O_BINARY)
        #endif
        let transport = BSPCommandTransport()
        // Only BSP frames may be written to the client's stdout.
        try await withDependencies {
            let output = $0.out
            $0.out = CommandOutput { data, _, flush in output.write(data, .stderr, flush) }
        } operation: {
            let server = XToolBuildServer(
                triple: triple ?? PackOperation.defaultTriple,
                scheme: scheme,
                connectionToClient: transport.connection,
                exitHandler: { _ in transport.connection.close() }
            )
            defer { await server.close() }
            try await transport.run(receiveHandler: server)
        }
    }
}
