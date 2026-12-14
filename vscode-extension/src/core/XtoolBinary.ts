import * as vscode from "vscode";
import * as cp from "child_process";

export interface ExecResult {
  readonly stdout: string;
  readonly stderr: string;
}

export class XtoolBinary implements vscode.Disposable {
  private terminal: vscode.Terminal | undefined;

  public get executablePath(): string {
    return (
      vscode.workspace.getConfiguration("xtool").get<string>("executablePath", "xtool") ||
      "xtool"
    );
  }

  public exec(args: readonly string[], timeoutMs = 8000): Promise<ExecResult> {
    return new Promise((resolve, reject) => {
      cp.execFile(
        this.executablePath,
        [...args],
        { timeout: timeoutMs },
        (err, stdout, stderr) => {
          if (err) {
            reject(new Error((stderr || err.message || "xtool command failed").trim()));
            return;
          }
          resolve({ stdout, stderr });
        }
      );
    });
  }

  public spawn(args: readonly string[]): cp.ChildProcessWithoutNullStreams {
    return cp.spawn(this.executablePath, [...args], {
      stdio: ["pipe", "pipe", "pipe"]
    });
  }

  public runInTerminal(args: readonly string[]): void {
    if (!this.terminal || this.terminal.exitStatus !== undefined) {
      this.terminal = vscode.window.createTerminal({
        name: "xtool",
        cwd: vscode.workspace.workspaceFolders?.[0]?.uri.fsPath
      });
    }
    this.terminal.show(true);
    const exe = this.executablePath;
    const commandLine = exe.includes(" ")
      ? `& "${exe}" ${args.join(" ")}`
      : `${exe} ${args.join(" ")}`;
    this.terminal.sendText(commandLine);
  }

  public dispose(): void {
    if (this.terminal) {
      this.terminal.dispose();
      this.terminal = undefined;
    }
  }
}
