@testable import AdaptyRecipes_SwiftUI
import AdaptyUI
import Testing

@MainActor
struct DemoStorePurchaseTests {
    let client = FakeAdaptyClient()

    func presentedStore(memory: IntroMemory = .empty()) async -> DemoStore {
        let store = DemoStore.test(client: client, memory: memory)
        await store.loadIntro()
        return store
    }

    @Test func successfulPurchaseUnlocksPremiumAndClosesTheFlow() async {
        let store = await presentedStore()

        store.purchaseFinished(.success(ProfileSnapshot(profileId: "p", isPremium: true)))

        #expect(store.isPremium)
        #expect(!store.isFlowPresented)
    }

    @Test func purchaseThatUnlocksNothingNamesTheAccessLevel() async {
        let store = await presentedStore()

        store.purchaseFinished(.success(ProfileSnapshot(profileId: "p", isPremium: false)))

        let problem = store.log.entries.first { $0.kind == .problem }
        #expect(problem?.values?.contains("premium") == true)
        #expect(!store.isFlowPresented)
    }

    /// The flow closes either way: without an alert the user would not know why nothing unlocked.
    @Test func purchaseThatUnlocksNothingSaysSoAfterTheFlowCloses() async {
        let store = await presentedStore()

        store.purchaseFinished(.success(ProfileSnapshot(profileId: "p", isPremium: false)))
        // An alert shown while the flow is still closing would be dropped.
        #expect(store.message == nil)
        store.flowDidDisappear()

        #expect(store.message?.title.en == "Premium is not active")
        #expect(store.message?.title.zh == "高级版未开通")
        #expect(isText(store.message?.text, either: "The details are in Profile > Data exchange.", or: "详情见“我的 > 数据交换”。"))
    }

    /// The flow can be gone already, for example after the grace period. The alert must not wait for the next flow.
    @Test func purchaseThatUnlocksNothingAfterTheFlowIsGoneSaysSoAtOnce() async {
        let store = await presentedStore()
        store.closeFlow()
        store.flowDidDisappear()

        store.purchaseFinished(.success(ProfileSnapshot(profileId: "p", isPremium: false)))
        #expect(store.message?.title.en == "Premium is not active")

        store.message = nil
        await store.loadIntro()
        store.handle(.close)
        store.flowDidDisappear()
        #expect(store.message == nil)
    }

    @Test func purchaseThatUnlocksPremiumClosesTheFlowWithoutAnAlert() async {
        let store = await presentedStore()

        store.purchaseFinished(.success(ProfileSnapshot(profileId: "p", isPremium: true)))
        store.flowDidDisappear()

        #expect(store.message == nil)
    }

    @Test func purchaseInTheIntroRemembersTheIntroAsFinished() async {
        let memory = IntroMemory.empty()
        let store = await presentedStore(memory: memory)

        store.purchaseFinished(.success(ProfileSnapshot(profileId: "p", isPremium: true)))

        #expect(memory.isIntroFinished)
    }

    @Test(arguments: [DemoStore.PurchaseOutcome.pending, .cancelled])
    func unfinishedPurchaseKeepsTheFlowOpen(outcome: DemoStore.PurchaseOutcome) async {
        let store = await presentedStore()

        store.purchaseFinished(outcome)

        #expect(store.isFlowPresented)
        #expect(!store.isPremium)
    }

    @Test func restoreWithPremiumClosesTheFlow() async {
        let store = await presentedStore()

        store.restoreFinished(ProfileSnapshot(profileId: "p", isPremium: true))

        #expect(!store.isFlowPresented)
        #expect(store.flowMessage == nil)
    }

    @Test func restoreWithoutPremiumSaysSoOverTheFlow() async {
        let store = await presentedStore()

        store.restoreFinished(ProfileSnapshot(profileId: "p", isPremium: false))

        #expect(store.isFlowPresented)
        #expect(store.flowMessage != nil)
    }

    @Test func failedPurchaseShowsAnAlertOverTheFlow() async {
        let store = await presentedStore()

        store.flowActionFailed("purchase", FakeError())

        #expect(store.isFlowPresented)
        #expect(store.flowMessage?.title.en == "Purchase failed")
        #expect(store.flowMessage?.title.zh == "购买失败")
        #expect(store.flowMessage?.text == "fake error")
        #expect(store.log.entries.first?.kind == .problem)
    }

    @Test func failedRestoreInTheFlowSaysSoOverTheFlow() async {
        let store = await presentedStore()

        store.flowActionFailed("restore", FakeError())

        #expect(store.isFlowPresented)
        #expect(store.flowMessage?.title.en == "Restore failed")
        #expect(store.flowMessage?.title.zh == "恢复购买失败")
        #expect(store.log.entries.first?.name == "restore")
    }

    /// The user tapped Restore, then Close before it ended. The alert must not wait for the next flow.
    @Test func restoreThatEndsWhileTheFlowClosesSaysSoAfterItIsGone() async {
        let store = await presentedStore()
        store.closeFlow()

        store.restoreFinished(ProfileSnapshot(profileId: "p", isPremium: false))
        #expect(store.flowMessage == nil)
        // An alert shown while the flow is still closing would be dropped.
        #expect(store.message == nil)
        store.flowDidDisappear()

        #expect(store.message?.title.en == "Nothing to restore")
    }

    @Test func restoreThatEndsAfterTheFlowIsGoneSaysSoAtOnce() async {
        let store = await presentedStore()
        store.closeFlow()
        store.flowDidDisappear()

        store.restoreFinished(ProfileSnapshot(profileId: "p", isPremium: false))

        #expect(store.flowMessage == nil)
        #expect(store.message?.title.en == "Nothing to restore")
    }

    @Test func purchaseThatFailsWhileTheFlowClosesSaysSoAfterItIsGone() async {
        let store = await presentedStore()
        store.closeFlow()

        store.flowActionFailed("purchase", FakeError())
        #expect(store.flowMessage == nil)
        #expect(store.message == nil)
        store.flowDidDisappear()

        #expect(store.message?.title.en == "Purchase failed")
    }

    @Test func restoreThatFailsAfterTheFlowIsGoneSaysSoAtOnce() async {
        let store = await presentedStore()
        store.closeFlow()
        store.flowDidDisappear()

        store.flowActionFailed("restore", FakeError())

        #expect(store.flowMessage == nil)
        #expect(store.message?.title.en == "Restore failed")
    }

    /// Only one alert waits for the flow to go: the first one, which says why the flow closed.
    @Test func failureWhileTheStoppedFlowClosesKeepsTheFirstAlert() async {
        let store = await presentedStore()
        store.flowReportedError(AdaptyUIError.adaptyUINotActivated)

        store.flowActionFailed("purchase", FakeError())
        store.flowDidDisappear()

        #expect(store.message?.title.en == "The flow stopped")
    }

    @Test func purchaseWithoutPremiumWhileTheStoppedFlowClosesKeepsTheFirstAlert() async {
        let store = await presentedStore()
        store.flowReportedError(AdaptyUIError.adaptyUINotActivated)

        store.purchaseFinished(.success(ProfileSnapshot(profileId: "p", isPremium: false)))
        store.flowDidDisappear()

        #expect(store.message?.title.en == "The flow stopped")
    }

    /// An alert left from the last flow must not show up over the next one.
    @Test func nextFlowOpensWithoutTheLastFlowsAlert() async {
        let store = await presentedStore()
        store.flowActionFailed("purchase", FakeError())
        store.closeFlow()
        store.flowDidDisappear()

        await store.loadIntro()

        #expect(store.isFlowPresented)
        #expect(store.flowMessage == nil)
    }

    @Test func restoreFromTheProfileScreenUpdatesPremium() async {
        client.restoreResult = ProfileSnapshot(profileId: "p", isPremium: true)
        let store = DemoStore.test(client: client)

        await store.restorePurchases()

        #expect(store.isPremium)
        // The user tapped a button: say that it worked.
        #expect(store.message?.title.en == "Purchases restored")
    }

    @Test func failedRestoreFromTheProfileScreenSaysSo() async {
        client.restoreError = FakeError()
        let store = DemoStore.test(client: client)

        await store.restorePurchases()

        #expect(store.message?.text == "fake error")
        #expect(store.log.entries.contains { $0.kind == .problem && $0.name == "restore" })
    }

    @Test func restoreWithoutAKeyDoesNothing() async {
        let store = DemoStore.test(client: client, settings: .test(key: ""))

        await store.restorePurchases()

        #expect(client.activatedKeys.isEmpty)
        #expect(store.message == nil)
    }

    @Test func restoreFromTheProfileScreenWithoutPurchasesSaysSo() async {
        let store = DemoStore.test(client: client)

        await store.restorePurchases()

        #expect(!store.isPremium)
        #expect(store.message?.title.en == "Nothing to restore")
    }
}
