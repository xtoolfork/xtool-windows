import Foundation
import ArgumentParser
import XCLIUtils
import XUtils

struct DevVSCodeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "vscode",
        abstract: "Set up F5 debugging on the device in VS Code",
        discussion: """
        Writes .vscode/tasks.json and .vscode/launch.json for the app in the current directory. \
        F5 then builds the app, installs it on the connected iPhone, launches it suspended \
        (`xtool dev run --debug`) and attaches lldb-dap to it, so breakpoints, stepping and \
        variables work in the editor.

        Needs the LLDB DAP extension (llvm-vs-code-extensions.lldb-dap) or the Swift extension, \
        whose lldb-dap comes with the Swift toolchain; an iOS 17+ device over USB. Build the app \
        once first (`xtool dev build`) so the app's executable is known.
        """
    )

    @Option(help: "The local port for debugserver")
    var port: UInt16 = 61613

    @Flag(help: "Overwrite existing .vscode/tasks.json and launch.json")
    var force = false

    static let taskLabel = "xtool: run for debugging"

    func run() async throws {
        let root = URL(filePath: FileManager.default.currentDirectoryPath)
        let products = root.appending(path: "xtool")
        guard let app = (try? FileManager.default.contentsOfDirectory(atPath: products.path))?
            .sorted()
            .first(where: { $0.hasSuffix(".app") && !$0.hasSuffix("-Runner.app") }) else {
            throw Console.Error("No app in \(products.path); run `xtool dev build` first.")
        }
        let info = NSDictionary(contentsOf: products.appending(path: "\(app)/Info.plist"))
        guard let executable = info?["CFBundleExecutable"] as? String else {
            throw Console.Error("\(app)/Info.plist has no CFBundleExecutable")
        }

        let vscode = root.appending(path: ".vscode")
        try FileManager.default.createDirectory(at: vscode, withIntermediateDirectories: true)
        let tasksURL = vscode.appending(path: "tasks.json")
        let launchURL = vscode.appending(path: "launch.json")
        if !force {
            for url in [tasksURL, launchURL] where FileManager.default.fileExists(atPath: url.path) {
                throw Console.Error("""
                \(url.path) exists; pass --force to replace it (or merge the xtool entries in by hand).
                """)
            }
        }

        let tasks: [String: Any] = [
            "version": "2.0.0",
            "tasks": [
                [
                    "label": Self.taskLabel,
                    "type": "process",
                    "command": "xtool",
                    "args": ["dev", "run", "--debug", "--debug-port", "\(port)"],
                    "isBackground": true,
                    "presentation": ["reveal": "always", "panel": "dedicated"],
                    "problemMatcher": [
                        "owner": "xtool",
                        "fileLocation": "absolute",
                        "pattern": [
                            "regexp": #"^(.*?):(\d+):(\d+): (error|warning): (.*)$"#,
                            "file": 1, "line": 2, "column": 3, "severity": 4, "message": 5,
                        ],
                        // ready once the debugserver bridge is up (see LaunchCommand)
                        "background": ["activeBegins": true, "beginsPattern": ".", "endsPattern": "^Serving debugserver"],
                    ],
                ],
                [
                    "label": "xtool: stop debugging",
                    "type": "process",
                    "command": "${input:xtoolStopDebugging}",
                    "problemMatcher": [],
                ],
            ],
            "inputs": [
                [
                    "id": "xtoolStopDebugging",
                    "type": "command",
                    "command": "workbench.action.tasks.terminate",
                    "args": Self.taskLabel,
                ],
            ],
        ]

        let launch: [String: Any] = [
            "version": "0.2.0",
            "configurations": [
                [
                    "name": "xtool: Debug on iPhone",
                    "type": "lldb-dap",
                    "request": "attach",
                    "program": "${workspaceFolder}/xtool/\(app)/\(executable)",
                    "preLaunchTask": Self.taskLabel,
                    "postDebugTask": "xtool: stop debugging",
                    "attachCommands": [
                        // without the device's shared cache lldb reads system libraries from device memory;
                        // `partial` is ~10x faster to the first breakpoint (see LaunchCommand)
                        "settings set target.memory-module-load-level partial",
                        // `xtool dev run --debug` writes the platform selection, with the device's
                        // system symbols as sysroot when xtool has them
                        "command source -s 1 \"${workspaceFolder}/xtool/platform.lldb\"",
                        "process connect -p gdb-remote connect://127.0.0.1:\(port)",
                        "process attach -n \(executable)",
                    ],
                ],
            ],
        ]

        try Self.write(tasks, to: tasksURL)
        try Self.write(launch, to: launchURL)
        d.out.print("""
        Wrote \(tasksURL.path) and \(launchURL.path).
        In VS Code: connect the iPhone over USB, set a breakpoint, press F5 ("xtool: Debug on iPhone").
        """)
    }

    private static func write(_ object: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: url)
    }
}
