@testable import AdaptyUIBuilder
import Testing

@Suite("Profile cache of a flow")
struct AdaptyUIProfileCacheTests {
    @Test("Virtual currencies are unknown until the first update")
    func unknownAtStart() {
        #expect(VS.ProfileCache().virtualCurrencies == nil)
    }

    @Test("An update reports whether the balances changed")
    func updateReportsChange() {
        let cache = VS.ProfileCache()
        let ten = VC.ProfileVariables(virtualCurrencies: ["COINS": 10])
        #expect(cache.update(ten))
        #expect(cache.update(ten) == false)
        #expect(cache.update(.init(virtualCurrencies: ["COINS": 11])))
        #expect(cache.virtualCurrencies == ["COINS": 11])
    }

    @Test("No currencies differ from unknown currencies")
    func emptyIsNotUnknown() {
        let cache = VS.ProfileCache()
        #expect(cache.update(.init(virtualCurrencies: [:])))
        #expect(cache.virtualCurrencies == [:])
    }
}
