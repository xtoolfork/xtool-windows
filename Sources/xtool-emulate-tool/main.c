// A stand-in for a build tool that xtool emulates (`strip`, `bitcode_strip`).
//
// It does what the toolset's `xtool-emulate-tool` shell script does elsewhere:
//
//     exec "${XTL_LOOPBACK_PATH}" _emulate "$0" "$@"
//
// Windows can't run a `#!/bin/sh` script as a tool, nor link one under several
// names without privileges, so there the SDK builder installs a copy of this
// executable under each emulated tool's name instead.

#ifdef _WIN32

#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

#define PATH_CAPACITY 32768

// Skips argv[0] in a raw command line, by the same rules the C runtime uses
// to split it, and returns the rest verbatim (including its leading space) so
// the arguments reach xtool with their original quoting.
static const wchar_t *skip_program_name(const wchar_t *cmd) {
    if (*cmd == L'"') {
        cmd++;
        while (*cmd && *cmd != L'"') cmd++;
        if (*cmd) cmd++;
    } else {
        while (*cmd && *cmd != L' ' && *cmd != L'\t') cmd++;
    }
    return cmd;
}

int wmain(void) {
    static wchar_t loopback[PATH_CAPACITY];
    static wchar_t self[PATH_CAPACITY];

    DWORD length = GetEnvironmentVariableW(L"XTL_LOOPBACK_PATH", loopback, PATH_CAPACITY);
    if (length == 0 || length >= PATH_CAPACITY) {
        fputs("xtool-emulate-tool: XTL_LOOPBACK_PATH is not set\n", stderr);
        return 1;
    }
    length = GetModuleFileNameW(NULL, self, PATH_CAPACITY);
    if (length == 0 || length >= PATH_CAPACITY) {
        fputs("xtool-emulate-tool: could not determine its own path\n", stderr);
        return 1;
    }

    const wchar_t *rest = skip_program_name(GetCommandLineW());
    size_t capacity = wcslen(loopback) + wcslen(self) + wcslen(rest) + 32;
    wchar_t *commandLine = malloc(capacity * sizeof(wchar_t));
    if (!commandLine) return 1;
    if (swprintf(commandLine, capacity, L"\"%ls\" _emulate \"%ls\"%ls", loopback, self, rest) < 0) {
        fputs("xtool-emulate-tool: command line too long\n", stderr);
        free(commandLine);
        return 1;
    }

    STARTUPINFOW startup = {0};
    startup.cb = sizeof startup;
    startup.dwFlags = STARTF_USESTDHANDLES;
    startup.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    startup.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
    startup.hStdError = GetStdHandle(STD_ERROR_HANDLE);
    PROCESS_INFORMATION process;
    if (!CreateProcessW(loopback, commandLine, NULL, NULL, TRUE, 0, NULL, NULL, &startup, &process)) {
        fprintf(stderr, "xtool-emulate-tool: could not start xtool (error %lu)\n", GetLastError());
        free(commandLine);
        return 1;
    }
    DWORD exitCode = 1;
    if (WaitForSingleObject(process.hProcess, INFINITE) != WAIT_OBJECT_0
        || !GetExitCodeProcess(process.hProcess, &exitCode)) {
        fprintf(stderr, "xtool-emulate-tool: could not wait for xtool (error %lu)\n", GetLastError());
        exitCode = 1;
    }
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    free(commandLine);
    return (int)exitCode;
}

#else

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(int argc, char **argv) {
    const char *loopback = getenv("XTL_LOOPBACK_PATH");
    if (!loopback) {
        fputs("xtool-emulate-tool: XTL_LOOPBACK_PATH is not set\n", stderr);
        return 1;
    }
    char **arguments = calloc((size_t)argc + 3, sizeof *arguments);
    if (!arguments) return 1;
    arguments[0] = (char *)loopback;
    arguments[1] = "_emulate";
    for (int i = 0; i < argc; i++) arguments[i + 2] = argv[i];
    execv(loopback, arguments);
    perror("xtool-emulate-tool");
    return 127;
}

#endif
