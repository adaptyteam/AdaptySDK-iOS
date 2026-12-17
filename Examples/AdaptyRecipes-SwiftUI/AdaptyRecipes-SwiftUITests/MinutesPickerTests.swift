@testable import AdaptyRecipes_SwiftUI
import Testing

struct MinutesPickerTests {
    @Test func startsFromTheValueTheFlowAlreadyHas() {
        let start = MinutesPickerStart(flowValue: 40)

        #expect(start.minutes == 40)
        #expect(!start.sendsOnAppear)
    }

    @Test func sendsTheInitialValueWhenTheFlowHasNone() {
        let start = MinutesPickerStart(flowValue: nil)

        #expect(start.minutes == FlowContract.MinutesPicker.initial)
        #expect(start.sendsOnAppear)
    }

    @Test func snapsAValueBetweenOptionsToTheNearestOne() {
        #expect(MinutesPickerStart(flowValue: 22).minutes == 20)
        #expect(MinutesPickerStart(flowValue: 500).minutes == 60)
    }

    @Test func valueBetweenOptionsIsSentSoTheFlowAgreesWithTheWheel() {
        let start = MinutesPickerStart(flowValue: 12)

        #expect(start.minutes == 10)
        #expect(start.sendsOnAppear)
    }

    @Test(arguments: [0.0, -5.0])
    func valueBelowTheWheelStartsAtTheShortestOption(flowValue: Double) {
        let start = MinutesPickerStart(flowValue: flowValue)

        #expect(start.minutes == 10)
        #expect(start.sendsOnAppear)
    }
}
