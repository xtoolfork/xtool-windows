import Foundation
import Testing
@testable import XToolSupport

struct SymbolsCommandTests {
    @Test func picksTheMainArm64eCache() {
        let root = URL(fileURLWithPath: "/tmp/cache", isDirectory: true)
        let dir = "/System/Library/Caches/com.apple.dyld/"
        let main = SymbolsCommand.mainCache(in: [
            dir + "dyld_shared_cache_arm64e.01",
            dir + "dyld_shared_cache_arm64e.symbols",
            dir + "dyld_shared_cache_arm64",
            dir + "dyld_shared_cache_arm64e",
        ], root: root)
        #expect(main?.path.hasSuffix("System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64e") == true)
        #expect(SymbolsCommand.mainCache(in: [dir + "dyld_shared_cache_arm64e.01"], root: root) == nil)
    }
}
