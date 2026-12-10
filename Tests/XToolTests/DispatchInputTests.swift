@testable import XUtils
import XCLIUtils
import CustomDump
import Foundation
import Testing
#if os(Windows)
import WinSDK
import ucrt
#endif

#if os(Windows)
private let nullDevice = "NUL"
/// Descriptor flags (fcntl) are POSIX-only; on Windows every descriptor reads as 0.
private func descriptorFlags(_ descriptor: CInt) -> CInt { 0 }
/// FileHandle has no descriptor on Windows; wrap a duplicate of the read end's HANDLE in a CRT
/// descriptor (the duplicate keeps the FileHandle's own close independent of the descriptor's).
private func readDescriptor(_ pipe: Pipe) -> FileDescriptor {
    var duplicate: HANDLE?
    let process = GetCurrentProcess()
    precondition(DuplicateHandle(
        process, pipe.fileHandleForReading._handle, process, &duplicate, 0, false, DWORD(DUPLICATE_SAME_ACCESS)
    ))
    return FileDescriptor(rawValue: _open_osfhandle(intptr_t(bitPattern: duplicate), _O_RDONLY))
}
#else
private func readDescriptor(_ pipe: Pipe) -> FileDescriptor {
    FileDescriptor(rawValue: pipe.fileHandleForReading.fileDescriptor)
}
private let nullDevice = "/dev/null"
private func descriptorFlags(_ descriptor: CInt) -> CInt { fcntl(descriptor, F_GETFL) }
#endif

@Suite(.timeLimit(.minutes(1)))
struct DispatchInputTests {
    @Test
    func commandInputReadsLinesAcrossDispatchBatches() async throws {
        let pipe = Pipe()
        let descriptor = readDescriptor(pipe)
        try pipe.fileHandleForWriting.write(contentsOf: Data("abfirst\r\n\nlast".utf8))
        try pipe.fileHandleForWriting.close()
        try await withReader(descriptor: descriptor, chunkSize: 2) { reader async throws in
            let input = CommandInput(read: { try await reader.read(upTo: $0) })
            #expect(try await input.read(upTo: .bytes(2)) == Data("ab".utf8))
            #expect(try await input.readLine() == "first")
            #expect(try await input.readLine() == "")
            #expect(try await input.readLine() == "last")
            #expect(try await input.read() == nil)
        }
    }

    @Test
    func pipeDeliversShortChunksBeforeEOF() async throws {
        let pipe = Pipe()
        let descriptor = readDescriptor(pipe)
        let flags = descriptorFlags(descriptor.rawValue)
        try await withReader(descriptor: descriptor) { reader in
            for bytes in [Data("first\n".utf8), Data([0, 255, 128])] {
                try pipe.fileHandleForWriting.write(contentsOf: bytes)
                let chunk = try await reader.read()
                expectNoDifference(chunk, bytes)
            }
            try pipe.fileHandleForWriting.close()
            #expect(try await reader.read() == nil)
            #expect(try await reader.read() == nil)
        }
        #expect(descriptorFlags(descriptor.rawValue) == flags)
    }

    @Test
    func pipePreservesBytesAcrossBatches() async throws {
        let pipe = Pipe()
        let descriptor = readDescriptor(pipe)
        let bytes = Data((0..<1027).map { UInt8(truncatingIfNeeded: $0) })
        try pipe.fileHandleForWriting.write(contentsOf: bytes)
        try pipe.fileHandleForWriting.close()
        try await withReader(descriptor: descriptor, chunkSize: 64) { reader in
            var received = Data()
            while let chunk = try await reader.read() {
                #expect(!chunk.isEmpty)
                #expect(chunk.count <= 64)
                received.append(chunk)
            }
            expectNoDifference(received, bytes)
        }
    }

    @Test(arguments: [false, true])
    @available(anyAppleOS 26.0, *)
    func closeFinishesBeforeOrDuringRead(pendingRead: Bool) async throws {
        let pipe = Pipe()
        let descriptor = readDescriptor(pipe)
        let flags = descriptorFlags(descriptor.rawValue)
        try await withReader(descriptor: descriptor) { reader async throws in
            if pendingRead {
                let reading = Task.immediate { try await reader.read() }
                defer { reading.cancel() }
                await reader.close()
                #expect(try await reading.value == nil)
            } else {
                await reader.close()
            }
            #expect(try await reader.read() == nil)
            await reader.close()
        }
        #expect(descriptorFlags(descriptor.rawValue) == flags)
    }

    @Test
    func nullInputClosesAfterEOF() async throws {
        let descriptor = try FileDescriptor.open(FilePath(nullDevice), .readOnly)
        defer { try? descriptor.close() }
        try await withReader(descriptor: descriptor) { reader async throws in
            #expect(try await reader.read() == nil)
            await reader.close()
            #expect(try await reader.read() == nil)
        }
        #expect(descriptorFlags(descriptor.rawValue) != -1)
    }

    #if !os(Windows)
    // Reading a write-only descriptor fails with EBADF on POSIX; Windows reports another error.
    @Test
    func readErrorSurvivesClose() async throws {
        let descriptor = try FileDescriptor.open(FilePath(nullDevice), .writeOnly)
        defer { try? descriptor.close() }
        try await withReader(descriptor: descriptor) { reader in
            await #expect(throws: Errno.badFileDescriptor) { try await reader.read() }
            await reader.close()
            await #expect(throws: Errno.badFileDescriptor) { try await reader.read() }
        }
    }
    #endif

    @Test
    func invalidDescriptorFailsDuringInitOrRead() async throws {
        // DispatchIO can report initialization failure before or after init returns.
        await #expect(throws: Errno.badFileDescriptor) {
            try await withReader(descriptor: FileDescriptor(rawValue: -1)) { reader in
                _ = try await reader.read()
            }
        }
    }

    @Test
    func fileReadsAreBoundedAndPreserveAllBytes() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let bytes = Data((0..<10_003).map { UInt8(truncatingIfNeeded: $0) })
        try bytes.write(to: path)
        let descriptor = try FileDescriptor.open(FilePath(path.path), .readOnly)
        defer { try? descriptor.close() }
        try await withReader(descriptor: descriptor, chunkSize: 1024) { reader in
            var received = Data()
            while let chunk = try await reader.read() {
                #expect(!chunk.isEmpty)
                #expect(chunk.count <= 1024)
                received.append(chunk)
            }
            expectNoDifference(received, bytes)
            #expect(try await reader.read() == nil)
        }
    }

    @Test
    func idleConsumerDoesNotStartAnotherBatch() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        try Data(repeating: 255, count: 16 * 1024).write(to: path)
        let descriptor = try FileDescriptor.open(FilePath(path.path), .readOnly)
        defer { try? descriptor.close() }
        try await withReader(descriptor: descriptor, chunkSize: 1024) { reader in
            #expect(try await reader.read() != nil)
            // Allow any unintended read-ahead to run while the consumer is idle.
            try await Task.sleep(for: .milliseconds(20))
            await reader.close()
            let offset = try descriptor.seek(offset: 0, from: .current)
            #expect(offset > 0)
            #expect(offset <= 1024)
        }
    }

    @Test
    func deinitClosesPendingIOAndRestoresDescriptor() async throws {
        let pipe = Pipe()
        let descriptor = readDescriptor(pipe)
        let flags = descriptorFlags(descriptor.rawValue)
        weak var weakReader: DispatchInput?
        do {
            let reader: DispatchInput = try DispatchInput(fileDesciptor: descriptor)
            weakReader = reader
            try pipe.fileHandleForWriting.write(contentsOf: Data("a".utf8))
            let chunk = try await withInputTestTimeout {
                try await reader.read()
            } cleanup: { [reader] in
                await reader.close()
            }
            expectNoDifference(chunk, Data("a".utf8))
            #if !os(Windows)
            #expect(descriptorFlags(descriptor.rawValue) & O_NONBLOCK != 0)
            #endif
        }
        #expect(weakReader == nil)
        // poll for channel.close() to finish
        let deadline = ContinuousClock.now + .seconds(30)
        while descriptorFlags(descriptor.rawValue) != flags {
            try #require(ContinuousClock.now < deadline, "Timed out waiting for input operation")
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private func withReader(
        descriptor: FileDescriptor,
        chunkSize: Int = DispatchInput.defaultChunkSize,
        operation: (DispatchInput) async throws -> Void,
    ) async throws {
        let reader = try DispatchInput(fileDesciptor: descriptor, chunkSize: chunkSize)
        defer { await reader.close() }
        try await withInputTestTimeout {
            try await operation(reader)
        } cleanup: {
            await reader.close()
        }
    }
}
