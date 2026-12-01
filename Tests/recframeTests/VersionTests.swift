import Testing

@testable import recframe

@Suite("recframeVersion")
struct VersionTests {
    @Test("`<major>.<minor>.<patch>` の書式である")
    func hasSemanticVersionFormat() {
        #expect(recframeVersion.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil)
    }
}
