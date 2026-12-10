extension Task<Never, Never> {
    public static func sleep(seconds: Double) async throws {
        // negative, NaN or huge values would trap converting to UInt64
        let nanoseconds = seconds * 1_000_000_000
        guard nanoseconds.isFinite, nanoseconds > 0 else { return try checkCancellation() }
        try await sleep(nanoseconds: nanoseconds >= Double(UInt64.max) ? .max : UInt64(nanoseconds))
    }
}
