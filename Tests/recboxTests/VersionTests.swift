import Testing

@testable import recbox

@Suite("recboxVersion")
struct VersionTests {
    @Test("`<major>.<minor>.<patch>` の書式である")
    func hasSemanticVersionFormat() {
        #expect(recboxVersion.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil)
    }
}
