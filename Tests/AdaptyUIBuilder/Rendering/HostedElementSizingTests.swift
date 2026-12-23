//
//  HostedElementSizingTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

/// Sizing authority of a hosted custom element (sizing design Rev 11 §4–5): offer states, the
/// published cap, offer tokens and their window, samples, and the answers of rule 4.
@Suite("Hosted custom element sizing", .serialized)
@MainActor
struct HostedElementSizingTests {
    // MARK: Offer states

    @Test("A zero offer moves an unknown attach to bootstrap, with no numeric max")
    func unknownToBootstrapOnZeroOffer() {
        let harness = ModelHarness(scale: 3)
        // 0.3 pt is below one physical pixel at 3x.
        harness.model.select(width: 0.3)
        #expect(harness.model.state == .bootstrap)
        harness.runFrame()
        #expect(harness.model.offerWindow.map(\.kind) == [.bootstrap])
        #expect(harness.offers.single?.maxWidthPoints == nil)

        // One physical pixel is a positive bound.
        harness.model.select(width: 1.0 / 3)
        harness.runFrame()
        #expect(harness.model.state == .selected)
        #expect(harness.model.offerWindow.map(\.kind) == [.bootstrap, .bounded])
    }

    @Test("A selected slot keeps its bound through a collapse")
    func selectedKeepsBoundThroughCollapse() {
        let harness = ModelHarness()
        harness.model.select(width: 200)
        harness.runFrame()
        harness.model.select(width: 0)
        harness.runFrame()
        #expect(harness.model.state == .selected)
        #expect(harness.offers.map(\.maxWidthPoints) == [200])

        // Unbounded is a selection too.
        harness.model.select(width: nil)
        harness.runFrame()
        #expect(harness.model.offerWindow.map(\.kind) == [.bounded, .unbounded])
        #expect(harness.offers.last?.maxWidthPoints == nil)
    }

    @Test("While the host width is zero an unknown attach keeps only its latest selection")
    func zeroHostWidthHoldsLatestSelection() {
        let harness = ModelHarness(host: 0)
        harness.model.select(width: 200)
        harness.model.select(width: 0)
        harness.runFrame()
        #expect(harness.offers.isEmpty)
        #expect(harness.model.state == .unknown)

        // The latest (zero) selection supersedes the positive one: bootstrap, not 200.
        harness.model.setHostWidth(300)
        harness.runFrame()
        #expect(harness.model.offerWindow.map(\.kind) == [.bootstrap])

        // A ready slot keeps its published cap while the host collapses, and nothing is published.
        harness.model.select(width: 250)
        harness.runFrame()
        harness.model.setHostWidth(0)
        harness.model.select(width: 100)
        harness.runFrame()
        #expect(harness.offers.map(\.maxWidthPoints) == [nil, 250])
        // Back to a positive width: one publication with the latest state.
        harness.model.setHostWidth(300)
        harness.runFrame()
        #expect(harness.offers.map(\.maxWidthPoints) == [nil, 250, 100])
    }

    @Test("An attach starts unknown: no offer before a selection, a fresh attach starts again")
    func attachStartsUnknown() async throws {
        let model = ModelHarness()
        #expect(model.model.state == .unknown)
        #expect(model.model.currentOffer == nil)
        model.model.setHostWidth(200)
        model.runFrame()
        #expect(model.offers.isEmpty)

        try await withGlobalResolver(nil) {
            let flow = try SizingFlow()
            try await flow.waitUntil { flow.renderer.offers.count == 1 }
            #expect(flow.renderer.log.prefix(2) == ["attached", "offer:1"])
            #expect(flow.attachment.sizingModel.offerWindow.map(\.kind) == [.bounded])
            #expect(flow.renderer.offers.single?.maxWidthPoints == 320)

            // A new attach (a new attachment) starts from unknown and from token 1.
            flow.model.shown = false
            try await flow.waitUntil { flow.renderer.log.last == "disposed" }
            flow.model.shown = true
            try await flow.waitUntil { flow.renderers.count == 2 && flow.renderer.offers.count == 1 }
            #expect(flow.renderer.offers.single?.token == 1)
            #expect(flow.renderer.log.prefix(2) == ["attached", "offer:1"])
        }
    }

    // MARK: Answers (rule 4)

    @Test("Before the first frame the answer is 0 × 1; a zero-high frame answers 1 pt")
    func answerBeforeFirstFrameIsZeroByOne() async throws {
        let harness = ModelHarness()
        #expect(harness.model.answer(ProposedViewSize(width: 200, height: 100)) == CGSize(width: 0, height: 1))
        #expect(harness.model.answer(.unspecified) == CGSize(width: 0, height: 1))

        try await withGlobalResolver(nil) {
            let flow = try SizingFlow(autoSubmit: false)
            try await flow.waitUntil { flow.renderer.offers.count == 1 }
            try await flow.waitUntil { flow.slotSize == CGSize(width: 0, height: 1) }

            let token = try #require(flow.renderer.offers.last?.token)
            flow.renderer.binding?.submitMeasuredSize(CGSize(width: 80, height: 0), forOffer: token)
            try await flow.waitUntil { flow.slotSize == CGSize(width: 80, height: 1) }
            flow.renderer.binding?.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: token)
            try await flow.waitUntil { flow.slotSize == CGSize(width: 80, height: 40) }
        }
    }

    @Test("A finite proposal answers min(frame, proposal, host ceiling)")
    func finiteProposalAnswersMinFrameProposalHost() {
        let harness = ModelHarness(host: 200)
        harness.select(nil)
        harness.sample(CGSize(width: 300, height: 40), token: 1)
        #expect(harness.model.answer(ProposedViewSize(width: 250, height: 10)) == CGSize(width: 200, height: 40))
        #expect(harness.model.answer(ProposedViewSize(width: 150, height: nil)) == CGSize(width: 150, height: 40))
        harness.sample(CGSize(width: 100, height: 40), token: 1)
        #expect(harness.model.answer(ProposedViewSize(width: 250, height: nil)) == CGSize(width: 100, height: 40))
        // The ideal width plays no part in a finite answer.
        #expect(harness.model.idealWidth == 100)
        harness.select(120)
        harness.sample(CGSize(width: 120, height: 40), token: 2)
        #expect(harness.model.idealWidth == 100)
        #expect(harness.model.answer(ProposedViewSize(width: 250, height: nil)).width == 120)

        // Host ceiling in pixels: 200.4 pt at 3x is 601 px.
        let scaled = ModelHarness(host: 200.4, scale: 3)
        scaled.select(nil)
        scaled.sample(CGSize(width: 300, height: 40), token: 1)
        #expect(scaled.model.answer(ProposedViewSize(width: 250, height: nil)).width == 601.0 / 3)
    }

    @Test("An unbounded proposal answers the ideal width, else the frame, else 0")
    func unboundedAnswersIdealOrFrame() {
        let harness = ModelHarness()
        #expect(harness.model.answer(ProposedViewSize(width: nil, height: nil)).width == 0)

        // A frame under a bounded offer confirms no ideal width: the frame answers.
        harness.select(120)
        harness.sample(CGSize(width: 120, height: 30), token: 1)
        #expect(harness.model.idealWidth == nil)
        #expect(harness.model.answer(ProposedViewSize(width: nil, height: nil)) == CGSize(width: 120, height: 30))
        #expect(harness.model.answer(ProposedViewSize(width: .infinity, height: nil)).width == 120)

        // Confirmed under an unbounded offer, the ideal width answers unbounded queries.
        harness.select(nil)
        harness.sample(CGSize(width: 181, height: 30), token: 2)
        harness.select(120)
        harness.sample(CGSize(width: 120, height: 30), token: 3)
        #expect(harness.model.idealWidth == 181)
        #expect(harness.model.answer(ProposedViewSize(width: nil, height: nil)) == CGSize(width: 181, height: 30))
        #expect(harness.model.answer(ProposedViewSize(width: .infinity, height: 5)).width == 181)
    }

    // MARK: Publication

    @Test("A bounded cap is clamped to the host width in physical pixels")
    func boundedCapIsHostClampedInPixels() {
        let harness = ModelHarness(host: 200)
        harness.select(300)
        #expect(harness.offers.single?.maxWidthPoints == 200)

        // Host 200.4 pt at 3x is 601.2 px, rounded down: the cap never exceeds the host.
        let scaled = ModelHarness(host: 200.4, scale: 3)
        scaled.select(300)
        #expect(scaled.offers.single?.maxWidthPoints == 601.0 / 3)

        // A host that grows again lifts the cap up to the raw offer.
        harness.model.setHostWidth(400)
        harness.runFrame()
        #expect(harness.offers.map(\.maxWidthPoints) == [200, 300])
    }

    @Test("A one-pixel change of the published cap publishes")
    func onePixelPublishedCapChangePublishes() {
        let harness = ModelHarness(scale: 3)
        harness.select(100)
        harness.select(100 + 1.0 / 3)
        #expect(harness.offers.map(\.maxWidthPoints) == [100, 301.0 / 3])
        #expect(harness.offers.map(\.token) == [1, 2])

        // A host one pixel narrower than the cap publishes too.
        harness.model.setHostWidth(100)
        harness.runFrame()
        #expect(harness.offers.map(\.maxWidthPoints) == [100, 301.0 / 3, 100])
    }

    @Test("Caps equal after quantization do not publish")
    func equalAfterQuantizationDoesNotPublish() {
        let harness = ModelHarness(scale: 3)
        harness.select(100)
        // 300.3 px rounds to 300 px.
        harness.select(100.1)
        #expect(harness.offers.count == 1)

        // A raw change hidden by the host clamp.
        let clamped = ModelHarness(host: 200)
        clamped.select(300)
        clamped.select(250)
        #expect(clamped.offers.map(\.maxWidthPoints) == [200])

        // A host change hidden by the clamp.
        clamped.model.setHostWidth(260)
        clamped.runFrame()
        clamped.model.setHostWidth(255)
        clamped.model.select(width: 250)
        clamped.runFrame()
        #expect(clamped.offers.map(\.maxWidthPoints) == [200, 250])
    }

    @Test("At most one offer per frame, with the latest state")
    func atMostOneOfferPerFrame() {
        let harness = ModelHarness()
        harness.model.select(width: 100)
        harness.model.select(width: 150)
        harness.model.setLayoutInputs(direction: .rightToLeft, scale: 1)
        harness.model.select(width: 250)
        // A selection never publishes synchronously; one callback is pending.
        #expect(harness.offers.isEmpty)
        #expect(harness.turns.count + harness.queue.count == 1)
        harness.runFrame()
        #expect(harness.offers.count == 1)
        #expect(harness.offers.single?.maxWidthPoints == 250)
        #expect(harness.offers.single?.direction == .rightToLeft)
    }

    @Test("The first offer, bounded or not, takes a turn; a later one waits for the frame")
    func firstOfferSkipsTheFrame() {
        for (width, published) in [(100, 100), (nil, nil), (0, nil)] as [(CGFloat?, CGFloat?)] {
            let harness = ModelHarness()
            harness.model.select(width: width)
            #expect(harness.offers.isEmpty, "never from inside the layout pass")
            #expect(harness.turns.count == 1 && harness.queue.isEmpty)
            harness.runTurn()
            #expect(harness.offers.map(\.token) == [1])
            #expect(harness.offers.map(\.maxWidthPoints) == [published])

            harness.model.select(width: 250)
            #expect(harness.turns.isEmpty && harness.queue.count == 1)
            harness.runFrameOnly()
            #expect(harness.offers.map(\.token) == [1, 2])
            #expect(harness.offers.map(\.maxWidthPoints) == [published, 250])
        }
    }

    @Test("A selection held for the host width goes out on a turn after the width arrives")
    func aLateHostWidthTakesATurn() {
        for host in [nil, 0] as [CGFloat?] {
            let harness = ModelHarness(host: host)
            harness.model.select(width: 100)
            harness.runTurns()
            #expect(harness.offers.isEmpty)
            #expect(harness.turns.isEmpty && harness.queue.isEmpty)

            harness.model.setHostWidth(320)
            harness.runTurn()
            #expect(harness.offers.map(\.maxWidthPoints) == [100])
        }
    }

    @Test("An attach that ends before the posted turn publishes nothing")
    func endBeforeTheTurnPublishesNothing() {
        let harness = ModelHarness()
        harness.model.select(width: 100)
        harness.model.end()
        harness.runTurns()
        harness.runFrameOnly()
        #expect(harness.offers.isEmpty)
    }

    /// The second slot of an `h_stack` gets two: it is placed next to an empty slot, then next to a
    /// measured one.
    @Test("Two slots in a row, a column and a pager get one offer each")
    func containersGiveOneOfferEach() async throws {
        func element(_ id: String) -> String {
            #"{"type": "custom", "custom_id": "\#(id)", "custom_type": "rating"}"#
        }
        func item(_ id: String) -> String {
            #"{"type": "grid_item", "weight": 1, "content": \#(element(id))}"#
        }
        let elements = "[\(element("a")), \(element("b"))]"
        let items = "[\(item("a")), \(item("b"))]"
        let containers: [(String, String, [String: [CGFloat]])] = [
            ("row", #"{"type": "row", "items": \#(items)}"#, ["a": [160], "b": [160]]),
            ("column", #"{"type": "column", "items": \#(items)}"#, ["a": [320], "b": [320]]),
            ("h_stack", #"{"type": "h_stack", "content": \#(elements)}"#, ["a": [160], "b": [320, 160]]),
            ("pager", #"{"type": "pager", "content": \#(elements)}"#, ["a": [320], "b": [320]]),
        ]
        try await withGlobalResolver(nil) {
            for (name, content, expected) in containers {
                let flow = try SizingFlow(content: content)
                for pass in 1 ... 2 {
                    await flow.settle()
                    #expect(flow.renderers.map(\.id).sorted() == ["a", "b"], "\(name), pass \(pass)")
                    for renderer in flow.renderers {
                        let widths = expected[renderer.id] ?? []
                        #expect(renderer.offers.map(\.maxWidthPoints) == widths, "\(name) \(renderer.id), pass \(pass)")
                        #expect(renderer.offers.map(\.token) == widths.indices.map { Int64($0 + 1) })
                    }
                }
                let widths = flow.renderers.map { "\($0.id)=\($0.offers.map(\.maxWidthPoints))" }.sorted()
                print("container widths: \(name) \(widths.joined(separator: " "))")
            }
        }
    }

    @Test("Offers wait for attached and stop when the attach ends")
    func offersFollowAttachedUntilEnd() {
        let harness = ModelHarness(ready: false)
        harness.model.select(width: 100)
        harness.runFrame()
        #expect(harness.offers.isEmpty)
        harness.model.markReady()
        harness.runFrame()
        #expect(harness.offers.map(\.maxWidthPoints) == [100])

        harness.model.select(width: 150)
        harness.model.end()
        harness.runFrame()
        harness.model.select(width: 200)
        harness.runFrame()
        #expect(harness.offers.count == 1)
        #expect(harness.model.frame == nil)
    }

    // MARK: Samples

    @Test("Two heights under one token both apply")
    func twoHeightsUnderOneToken() {
        let harness = ModelHarness()
        harness.select(200)
        harness.sample(CGSize(width: 100, height: 40), token: 1)
        harness.sample(CGSize(width: 100, height: 60), token: 1)
        #expect(harness.model.frame == CGSize(width: 100, height: 60))
        #expect(harness.model.answer(ProposedViewSize(width: 200, height: nil)) == CGSize(width: 100, height: 60))
    }

    @Test("A sample for an old token updates the frame, not the ideal width")
    func sampleForOldTokenUpdatesFrameNotIdealWidth() throws {
        let harness = ModelHarness()
        harness.select(nil)
        harness.sample(CGSize(width: 181, height: 30), token: 1)
        harness.select(120)
        #expect(harness.model.idealWidth == 181)

        // Late, for the old bounded token 2 while token 3 (unbounded) is current.
        harness.select(nil)
        harness.sample(CGSize(width: 120, height: 30), token: 2)
        #expect(harness.model.frame == CGSize(width: 120, height: 30))
        #expect(harness.model.idealWidth == 181)
        #expect(harness.model.lastSampleOffer?.token == 2)

        // An unbounded token pushed out of the last-16 window no longer confirms.
        for width in stride(from: CGFloat(10), through: 170, by: 10) { harness.select(width) }
        #expect(harness.model.offerWindow.count == 16)
        #expect(!harness.model.offerWindow.contains { $0.token == 3 })
        harness.sample(CGSize(width: 160, height: 30), token: 3)
        #expect(harness.model.frame == CGSize(width: 160, height: 30))
        #expect(harness.model.idealWidth == 181)

        // An unbounded token still in the window confirms, even when not the latest.
        harness.select(nil)
        let unbounded = try #require(harness.offers.last?.token)
        harness.select(100)
        harness.sample(CGSize(width: 175, height: 30), token: unbounded)
        #expect(harness.model.idealWidth == 175)

        // A token that was never issued is rejected outright (M1): nothing changes.
        harness.sample(CGSize(width: 150, height: 30), token: 99)
        #expect(harness.model.frame == CGSize(width: 175, height: 30))
        #expect(harness.model.idealWidth == 175)
        #expect(harness.model.lastSampleOffer?.token == unbounded)
    }

    @Test("A superseded sample is ignored (per-binding serial)")
    func supersededSampleIsIgnored() {
        let harness = ModelHarness()
        harness.select(200)
        #expect(harness.model.applySample(serial: 2, size: CGSize(width: 90, height: 30), token: 1))
        #expect(!harness.model.applySample(serial: 1, size: CGSize(width: 50, height: 20), token: 1))
        #expect(!harness.model.applySample(serial: 2, size: CGSize(width: 60, height: 20), token: 1))
        #expect(harness.model.frame == CGSize(width: 90, height: 30))

        // A new binding starts its serials again.
        harness.model.clearFrame()
        #expect(harness.model.frame == nil)
        #expect(harness.model.applySample(serial: 1, size: CGSize(width: 70, height: 20), token: 1))
        #expect(harness.model.frame == CGSize(width: 70, height: 20))
    }

    @Test("Samples compare in physical pixels; only a change re-runs the layout")
    func samplesCompareInPixels() {
        let harness = ModelHarness(scale: 3)
        harness.select(200)
        harness.sample(CGSize(width: 100, height: 40), token: 1)
        let invalidations = harness.invalidations
        // 300.03 px rounds to 300: not a change.
        harness.sample(CGSize(width: 100.01, height: 40), token: 1)
        #expect(harness.invalidations == invalidations)
        #expect(harness.model.frame == CGSize(width: 100, height: 40))
        // An unchanged size under a new unbounded token confirms a new ideal width: re-run.
        harness.select(nil)
        harness.sample(CGSize(width: 100, height: 40), token: 2)
        #expect(harness.model.idealWidth == 100)
        #expect(harness.invalidations == invalidations + 1)
        // A raw-offer change alone re-runs nothing.
        harness.select(150)
        #expect(harness.invalidations == invalidations + 1)
    }

    @Test("Unbinding clears frame and ideal width")
    func unbindClearsFrame() async throws {
        try await withGlobalResolver(nil) {
            let flow = try SizingFlow()
            try await flow.waitUntil { flow.slotSize == CGSize(width: 181, height: 40) }
            flow.renderer.binding?.unbind()
            #expect(flow.attachment.frame == nil)
            try await flow.waitUntil { flow.slotSize == CGSize(width: 0, height: 1) }
        }
    }

    @Test("Sizing queries select nothing: only placement offers")
    func queriesHaveNoSideEffects() async throws {
        try await withGlobalResolver(nil) {
            // The parent asks unbounded, zero and 50 pt after placing with 320.
            let flow = try SizingFlow(queries: [.unspecified, ProposedViewSize(width: 0, height: nil), ProposedViewSize(width: 50, height: 10)])
            try await flow.waitUntil { flow.slotSize == CGSize(width: 181, height: 40) }
            await flow.settle(frames: 20)
            #expect(flow.attachment.sizingModel.offerWindow.map(\.kind) == [.bounded])
            #expect(flow.renderer.offers.map(\.maxWidthPoints) == [320])
        }
    }

    // MARK: Boxes (real UIBuilder layout)

    @Test("A shrink + max box settles at the max, also for content narrower under the cap")
    func shrinkMaxSettlesAtMax() async throws {
        try await withGlobalResolver(nil) {
            // 181 pt unbounded, and 20 pt narrower than any cap below that.
            let flow = try SizingFlow(
                content: box(#"{"shrink": 0, "max": 120}"#),
                width: { cap in cap.map { $0 >= 181 ? 181 : max($0 - 20, 0) } ?? 181 }
            )
            try await flow.waitUntil { flow.renderer.offers.last?.maxWidthPoints == 120 && flow.slotSize?.width == 100 }
            await flow.settle(frames: 20)
            #expect(flow.attachment.sizingModel.offerWindow.map(\.kind) == [.unbounded, .bounded])
            #expect(flow.renderer.offers.last?.maxWidthPoints == 120)
            #expect(flow.attachment.frame?.width == 100)
            #expect(flow.slotSize?.width == 100)
            // The hugging element is centred in its 120 pt box.
            #expect(flow.slotOrigin?.x == 10)
        }
    }

    @Test("A min box offers its floor first, then its measured proposal (120 → 200 → 181)")
    func minBoxFloorThenProposal() async throws {
        try await withGlobalResolver(nil) {
            let flow = try SizingFlow(content: box(#"{"min": 120}"#), frameWidth: 200)
            try await flow.waitUntil { flow.slotSize?.width == 181 }
            await flow.settle(frames: 20)
            #expect(flow.renderer.offers.map(\.maxWidthPoints) == [120, 200])
            #expect(flow.attachment.frame?.width == 181)
            #expect(flow.slotSize?.width == 181)
        }
    }

    @Test("The measured width handed back is not a new offer; any other narrower width is")
    func ownWidthIsNotANewOffer() {
        for (raw, own) in [(120, 96), (nil, 240)] as [(CGFloat?, CGFloat)] {
            let harness = ModelHarness(scale: 3)
            harness.select(raw)
            harness.sample(CGSize(width: own, height: 60), token: 1)
            harness.select(own)
            harness.select(own + 0.3)
            #expect(harness.offers.map(\.maxWidthPoints) == [raw])

            harness.select(own - 10)
            harness.select(300)
            #expect(harness.offers.map(\.maxWidthPoints) == [raw, own - 10, 300])
        }
    }

    @Test("A limit of exactly the own width waits for a new size; one pixel less is offered at once")
    func onlyTheExactOwnWidthWaits() {
        // Thirds of a point at 3x, the last one as Yoga reports it: a 32-bit float just below 800 px.
        let widths: [(scale: CGFloat, own: CGFloat)] = [(1, 240), (2, 240), (3, 240), (3, 200.0 / 3), (3, CGFloat(Float(800.0 / 3)))]
        for (scale, own) in widths {
            let exact = ModelHarness(scale: scale)
            exact.select(320)
            exact.sample(CGSize(width: own, height: 40), token: 1)
            exact.select(own)
            exact.select(own)
            #expect(exact.offers.map(\.maxWidthPoints) == [320], "\(own) at \(scale)x")
            exact.sample(CGSize(width: 300, height: 40), token: 1)
            exact.select(own)
            #expect(exact.offers.count == 2, "\(own) at \(scale)x")

            let narrower = ModelHarness(scale: scale)
            narrower.select(320)
            narrower.sample(CGSize(width: own, height: 40), token: 1)
            narrower.select(own - 1 / scale)
            #expect(narrower.offers.count == 2, "\(own) at \(scale)x")
            #expect(narrower.offers.last?.maxWidthPoints == ((own * scale).rounded() - 1) / scale)
        }
    }

    /// The scroll view rounds the width of a hugging page: 204.87 pt would come back as 204.67.
    @Test("A component with a width between pixels settles in a scroll view")
    func widthBetweenPixelsSettlesInAScrollView() async throws {
        try await withGlobalResolver(nil) {
            let flow = try SizingFlow(
                content: #"{"type": "box", "padding": 16, "content": \#(custom)}"#,
                frameWidth: 402,
                scrolls: true,
                width: { cap in (cap ?? 300) * 0.5537 }
            )
            try await flow.waitUntil { flow.renderer.offers.count >= 1 && flow.attachment.frame != nil }
            await flow.settle(frames: 30)
            #expect(flow.renderer.offers.map(\.maxWidthPoints) == [nil, 370])
        }
    }

    /// Taken for 120, the measured 119.9 would fill the box, which would then place the slot with the full
    /// width and get the short layout back, without end.
    @Test("A width just below the floor of a box is not rounded up to it")
    func widthJustBelowTheFloorOfABoxSettles() async throws {
        try await withGlobalResolver(nil) {
            let flow = try SizingFlow(
                content: #"{"type": "box", "width": {"min": 120}, "height": {"min": 150}, "content": \#(custom)}"#,
                height: { cap in (cap ?? 320) <= 120 ? 180 : 40 },
                width: { cap in (cap ?? 320) <= 120 ? 119.9 : 100 }
            )
            try await flow.waitUntil { flow.attachment.frame != nil }
            await flow.settle(frames: 30)
            #expect(flow.renderer.offers.map(\.maxWidthPoints) == [120])
            #expect(flow.attachment.frame == CGSize(width: 119.9, height: 180))
        }
    }

    /// The minimum lifts the box above the 40 pt component, so it places the slot with the slot's own width.
    @Test("A component that takes a share of its offer settles in a min height box")
    func shareOfTheOfferSettlesInAMinHeightBox() async throws {
        try await withGlobalResolver(nil) {
            let flow = try SizingFlow(
                content: #"{"type": "box", "height": {"min": 150}, "content": \#(custom)}"#,
                width: { cap in (cap ?? 300) * 0.8 }
            )
            try await flow.waitUntil { flow.slotSize?.width == 240 }
            await flow.settle(frames: 30)
            #expect(flow.renderer.offers.count == 1)
            #expect(flow.slotSize?.width == 240)
        }
    }

    @Test("A parent as narrow as the component is offered once the component outgrows it")
    func parentAsNarrowAsTheComponentIsOfferedOnceOutgrown() async throws {
        try await withGlobalResolver(nil) {
            let flow = try SizingFlow(width: { cap in (cap ?? 320) * 0.75 })
            try await flow.waitUntil { flow.slotSize?.width == 240 }
            flow.model.frameWidth = 240
            await flow.settle(frames: 10)
            #expect(flow.renderer.offers.map(\.maxWidthPoints) == [320])

            flow.renderer.binding?.submitMeasuredSize(CGSize(width: 300, height: 40), forOffer: 1)
            try await flow.waitUntil { flow.slotSize?.width == 180 }
            await flow.settle(frames: 10)
            #expect(flow.renderer.offers.map(\.maxWidthPoints) == [320, 240])
        }
    }

    // MARK: Tokens

    @Test("A binding-only update keeps the token")
    func bindingOnlyUpdateKeepsToken() async throws {
        try await withGlobalResolver(nil) {
            let flow = try SizingFlow()
            try await flow.waitUntil { flow.slotSize == CGSize(width: 181, height: 40) }
            await flow.settle()
            let offers = flow.renderer.offers
            #expect(offers.map(\.token) == [1])

            try flow.setBound(2)
            try await flow.waitUntil { flow.renderer.log.contains("update") }
            await flow.settle()
            #expect(flow.renderer.offers == offers)
        }
    }

    @Test("A direction or display scale change renews the token without an update")
    func directionOrScaleRenewsToken() async throws {
        try await withGlobalResolver(nil) {
            let flow = try SizingFlow()
            try await flow.waitUntil { flow.renderer.offers.count == 1 }
            #expect(flow.renderer.offers.last?.direction == .leftToRight)

            flow.model.direction = .rightToLeft
            try await flow.waitUntil { flow.renderer.offers.count == 2 }
            #expect(flow.renderer.offers.last?.token == 2)
            #expect(flow.renderer.offers.last?.direction == .rightToLeft)
            #expect(flow.renderer.offers.last?.maxWidthPoints == 320)

            flow.model.scale = 2
            try await flow.waitUntil { flow.renderer.offers.count == 3 }
            #expect(flow.renderer.offers.last?.token == 3)
            #expect(flow.renderer.offers.last?.maxWidthPoints == 320)
            #expect(!flow.renderer.log.contains("update"))
        }

        // The same at model level.
        let harness = ModelHarness()
        harness.select(100)
        harness.model.setLayoutInputs(direction: .leftToRight, scale: 2)
        harness.runFrame()
        harness.model.setLayoutInputs(direction: .leftToRight, scale: 2)
        harness.runFrame()
        #expect(harness.offers.map(\.token) == [1, 2])
    }

    // Task 10f: monotonic token acceptance.

    @Test("A late sample for a token older than the applied one is rejected")
    func lateSampleForOlderTokenIsRejected() {
        let harness = ModelHarness()
        harness.select(nil)
        harness.select(160)
        #expect(harness.offers.map(\.token) == [1, 2])
        harness.sample(CGSize(width: 160, height: 148), token: 2)
        let invalidations = harness.invalidations
        harness.sample(CGSize(width: 240, height: 131.33), token: 1)
        #expect(harness.model.frame == CGSize(width: 160, height: 148))
        #expect(harness.model.lastSampleOffer?.token == 2)
        #expect(harness.invalidations == invalidations)
    }

    @Test("Old-token samples are accepted while no newer token was applied")
    func oldTokenAcceptedUntilNewerApplied() {
        let harness = ModelHarness()
        harness.select(nil)
        harness.select(160)
        harness.sample(CGSize(width: 200, height: 40), token: 1)
        harness.sample(CGSize(width: 210, height: 50), token: 1)
        #expect(harness.model.frame == CGSize(width: 210, height: 50))
    }

    @Test("A rejected stale sample neither relayouts nor blocks a following changed sample of the applied token")
    func changedSampleAfterRejectedStaleSampleIsApplied() {
        let harness = ModelHarness()
        harness.select(nil)
        harness.select(160)
        harness.sample(CGSize(width: 160, height: 148), token: 2)
        let invalidations = harness.invalidations
        harness.sample(CGSize(width: 240, height: 131.33), token: 1)
        #expect(harness.model.frame == CGSize(width: 160, height: 148))
        #expect(harness.invalidations == invalidations)
        harness.sample(CGSize(width: 160, height: 200), token: 2)
        #expect(harness.model.frame == CGSize(width: 160, height: 200))
        #expect(harness.model.lastSampleOffer?.token == 2)
        #expect(harness.invalidations == invalidations + 1)
    }

    @Test("A rejected stale sample leaves the confirmed ideal width alone")
    func rejectedStaleSampleKeepsIdealWidth() {
        let harness = ModelHarness()
        harness.select(160)
        harness.select(nil)
        #expect(harness.model.offerWindow.map(\.kind) == [.bounded, .unbounded])
        harness.sample(CGSize(width: 300, height: 40), token: 2)
        #expect(harness.model.idealWidth == 300)
        harness.sample(CGSize(width: 150, height: 40), token: 1)
        #expect(harness.model.idealWidth == 300)
        #expect(harness.model.frame == CGSize(width: 300, height: 40))
    }

    @Test("A token that was never issued is rejected and does not become the applied token")
    func futureTokenIsRejected() {
        let harness = ModelHarness()
        harness.select(nil)
        harness.select(160)
        #expect(harness.offers.map(\.token) == [1, 2])
        let invalidations = harness.invalidations
        harness.sample(CGSize(width: 99, height: 99), token: 1000)
        harness.sample(CGSize(width: 99, height: 99), token: 3)
        #expect(harness.model.frame == nil)
        #expect(harness.model.lastSampleOffer == nil)
        #expect(harness.invalidations == invalidations)
        // The correct tokens keep working, the old one included (no applied token yet).
        harness.sample(CGSize(width: 120, height: 30), token: 1)
        #expect(harness.model.frame == CGSize(width: 120, height: 30))
        harness.sample(CGSize(width: 160, height: 30), token: 2)
        #expect(harness.model.frame == CGSize(width: 160, height: 30))
    }

    @Test("A new binding resets the applied token")
    func clearFrameResetsAppliedToken() {
        let harness = ModelHarness()
        harness.select(nil)
        harness.select(160)
        harness.sample(CGSize(width: 160, height: 40), token: 2)
        harness.model.clearFrame()
        harness.sample(CGSize(width: 200, height: 40), token: 1)
        #expect(harness.model.frame == CGSize(width: 200, height: 40))
    }

    @Test("An equal-token re-sample is accepted")
    func equalTokenResampleAccepted() {
        let harness = ModelHarness()
        harness.select(nil)
        harness.select(160)
        harness.sample(CGSize(width: 160, height: 40), token: 2)
        harness.sample(CGSize(width: 160, height: 60), token: 2)
        #expect(harness.model.frame == CGSize(width: 160, height: 60))
    }
}

// MARK: - Model harness

/// Drives the sizing model with manual frame and main-queue turn queues at host width `host`.
@MainActor
private final class ModelHarness {
    /// Frames.
    private(set) var queue: [@MainActor () -> Void] = []
    private(set) var turns: [@MainActor () -> Void] = []
    private(set) var offers: [AdaptySlotOffer] = []
    private(set) var invalidations = 0
    private var serial: Int64 = 0
    private(set) var model: HostedSlotSizingModel!

    init(host: CGFloat? = 320, scale: CGFloat = 1, ready: Bool = true) {
        model = HostedSlotSizingModel(
            schedule: { [unowned self] in queue.append($0) },
            postTurn: { [unowned self] in turns.append($0) },
            publish: { [unowned self] in offers.append($0) },
            invalidate: { [unowned self] in invalidations += 1 }
        )
        model.setLayoutInputs(direction: .leftToRight, scale: scale)
        model.setHostWidth(host)
        if ready { model.markReady() }
        runFrame()
    }

    /// Exactly one turn, if there is one.
    func runTurn() {
        guard !turns.isEmpty else { return }
        turns.removeFirst()()
    }

    /// Turns until none is left, those posted meanwhile included.
    func runTurns() {
        while !turns.isEmpty { runTurn() }
    }

    /// One batch of frames; the turns stay.
    func runFrameOnly() {
        let batch = queue
        queue = []
        batch.forEach { $0() }
    }

    /// The main queue drains before the display frame.
    func runFrame() {
        runTurns()
        runFrameOnly()
    }

    /// One selection followed by its turns and its frame.
    func select(_ width: CGFloat?) {
        model.select(width: width)
        runFrame()
    }

    func sample(_ size: CGSize, token: Int64) {
        serial += 1
        model.applySample(serial: serial, size: size, token: token)
    }
}

// MARK: - Flow harness

private let custom = #"{"type": "custom", "custom_id": "hero", "custom_type": "rating"}"#

private func box(_ width: String, content: String = custom) -> String {
    #"{"type": "box", "width": \#(width), "content": \#(content)}"#
}

/// Binds a child on `attached` and answers every offer with a measured size, one main-queue
/// turn later (as a Fabric commit would): `width(cap)` wide and `height(cap)` high.
@MainActor
private final class SizingRenderer: AdaptyHostedElementRenderer {
    private(set) var log: [String] = []
    private(set) var offers: [AdaptySlotOffer] = []
    private(set) var slot: (any AdaptySlotAttachment)?
    private(set) var binding: (any AdaptySlotBinding)?
    let id: String
    let width: (CGFloat?) -> CGFloat
    let height: (CGFloat?) -> CGFloat
    let autoSubmit: Bool

    init(id: String, width: @escaping (CGFloat?) -> CGFloat, height: @escaping (CGFloat?) -> CGFloat, autoSubmit: Bool) {
        self.id = id
        self.height = height
        self.width = width
        self.autoSubmit = autoSubmit
    }

    func attached(_ slot: any AdaptySlotAttachment, context _: AdaptyUICustomElementContext) {
        log.append("attached")
        self.slot = slot
        let child = UIView()
        binding = slot.bind(child: child)
    }

    func update(context _: AdaptyUICustomElementContext) {
        log.append("update")
    }

    func offer(_ offer: AdaptySlotOffer) {
        log.append("offer:\(offer.token)")
        offers.append(offer)
        guard autoSubmit else { return }
        let size = CGSize(width: width(offer.maxWidthPoints), height: height(offer.maxWidthPoints))
        DispatchQueue.main.async { [weak self] in
            self?.binding?.submitMeasuredSize(size, forOffer: offer.token)
        }
    }

    func disposed() {
        log.append("disposed")
    }
}

@MainActor
private final class RendererProbe {
    var renderers: [SizingRenderer] = []
}

@MainActor
private final class SizingModel: ObservableObject {
    @Published var shown = true
    @Published var hostWidth: CGFloat? = 320
    @Published var frameWidth: CGFloat = 320
    @Published var direction = LayoutDirection.leftToRight
    @Published var scale: CGFloat = 3
}

/// A flow screen whose content is `content`, rendered by UIBuilder with a `frameWidth` × 200 proposal;
/// `rating` elements are hosted by `SizingRenderer`s.
@MainActor
private final class SizingFlow {
    let model = SizingModel()
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen
    let instance: VS.ScreenInstance
    private let probe = RendererProbe()
    private var window: UIWindow!

    var renderers: [SizingRenderer] { probe.renderers }

    var renderer: SizingRenderer { renderers.last! }
    var attachment: HostedSlotAttachment { renderer.slot as! HostedSlotAttachment }
    /// Size and origin SwiftUI gave the slot, in the frame's coordinates.
    var slotSize: CGSize? { attachment.container.superview?.bounds.size }
    var slotOrigin: CGPoint? {
        guard let frameView = attachment.container.superview, let root = window.rootViewController?.view else { return nil }
        return frameView.convert(CGPoint.zero, to: root)
    }

    private static let variable = VC.Variable(path: ["rating"], setter: nil, scope: .global, converter: nil)

    init(
        content: String = custom,
        frameWidth: CGFloat = 320,
        scrolls: Bool = false,
        queries: [ProposedViewSize] = [],
        autoSubmit: Bool = true,
        height: @escaping (CGFloat?) -> CGFloat = { _ in 40 },
        width: @escaping (CGFloat?) -> CGFloat = { cap in min(181, cap ?? 181) }
    ) throws {
        let probe = probe
        let composite = AdaptyUIHostedElements { type, id in
            guard type == "rating" else { return nil }
            return {
                let renderer = SizingRenderer(id: id, width: width, height: height, autoSubmit: autoSubmit)
                probe.renderers.append(renderer)
                return renderer
            }
        }
        let schema = try AdaptyUISchema(
            from: #"{"format": "5.2.0", "screens": {"main": {"content": \#(content)}}}"#,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "hosted-sizing-test",
            withLocaleId: "en",
            envoriment: .hostedSizingTest
        )
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "hosted-sizing-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: composite
        )
        screen = try #require(viewConfiguration.screens["main"])
        instance = VS.ScreenInstance(id: "screen-instance", navigatorId: "root", configuration: screen, contextPath: ["Screens", "main"])
        try setBound(1)
        model.frameWidth = frameWidth
        model.hostWidth = max(320, frameWidth)

        let root = SizingRoot(
            model: model,
            configuration: configuration,
            screen: screen,
            instance: instance,
            scrolls: scrolls,
            queries: queries
        )
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        window.rootViewController?.view.layoutIfNeeded()
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    func setBound(_ value: Double) throws {
        try configuration.stateViewModel.stateHolder.current.setValue(
            variable: Self.variable,
            value: value,
            screenInstance: instance
        )
    }

    func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
        window.rootViewController?.view.setNeedsLayout()
        window.rootViewController?.view.layoutIfNeeded()
        try await pollUntil(sourceLocation: sourceLocation, condition)
    }

    /// Lets display frames, the main queue and layout passes run.
    func settle(frames: Int = 5) async {
        for _ in 0 ..< frames {
            window.rootViewController?.view.setNeedsLayout()
            window.rootViewController?.view.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}

private struct SizingRoot: View {
    @ObservedObject var model: SizingModel
    // Not the flow itself: it holds the window, which would keep both alive.
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen
    let instance: VS.ScreenInstance
    /// The content hugs in a scroll view instead of taking the proposal directly.
    let scrolls: Bool
    let queries: [ProposedViewSize]

    var body: some View {
        Group {
            if scrolls {
                ScrollView { AdaptyUIElementView(screen.content, screenHolderBuilder: { EmptyView() }) }
                    .frame(width: model.frameWidth, height: 200)
            } else {
                ProposingRoot(proposal: ProposedViewSize(width: model.frameWidth, height: 200), queries: queries) {
                    if model.shown {
                        AdaptyUIElementView(screen.content, screenHolderBuilder: { EmptyView() })
                    }
                }
            }
        }
        .withElementPool(screen.poolElements)
        .environmentObject(AdaptyUIEventBus())
        .withScreenInstance(instance)
        .withCustomElementsHostWidth(model.hostWidth)
        .environment(\.layoutDirection, model.direction)
        .environment(\.displayScale, model.scale)
        .environmentObjects(
            stateViewModel: configuration.stateViewModel,
            flowViewModel: configuration.flowViewModel,
            productsViewModel: configuration.productsViewModel,
            tagResolverViewModel: configuration.tagResolverViewModel,
            timerViewModel: configuration.timerViewModel,
            screensViewModel: configuration.screensViewModel,
            assetsViewModel: configuration.assetsViewModel,
            customElementsViewModel: configuration.customElementsViewModel
        )
        .frame(width: 400, height: 400, alignment: .topLeading)
        .ignoresSafeArea()
    }
}

/// Proposes `proposal` to its content and places it at the origin with the same proposal. A
/// `ZStack` would place it with its own hugged size and echo the element's width back as an offer.
/// After placing, it asks the content its size for each of `queries`.
private struct ProposingRoot: Layout {
    let proposal: ProposedViewSize
    var queries: [ProposedViewSize] = []

    func sizeThatFits(proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
        for query in queries { _ = subviews.first?.sizeThatFits(query) }
    }
}

private extension Array {
    var single: Element? { count == 1 ? first : nil }
}

private extension VC.EnvironmentConstants {
    static let hostedSizingTest = Self(
        sdkVersion: "test",
        osName: "test",
        osVersion: "test",
        deviceModel: "test",
        appBundleId: nil,
        appVersion: nil,
        appBuild: nil,
        appCurrentLocale: nil,
        userLocales: [],
        userUses24HourClock: true,
        flow: .init(
            placementId: "test",
            variationId: "test",
            variationName: nil,
            abTestName: "test",
            name: "test",
            products: []
        )
    )
}

#endif
