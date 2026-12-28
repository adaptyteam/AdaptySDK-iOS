@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite("Pager Cycle Content Parsing", .tags(.codable))
struct PagerCycleContentParsingTests {
    @Test("Without cycle_content the content is not cycled", arguments: [
        Json(##"{"type":"pager","content":[{"type":"text","string_id":"1"}]}"##),
        Json(##"{"type":"pager","content":[{"type":"text","string_id":"1"},{"type":"text","string_id":"2"}]}"##),
    ])
    func absent(json: Json) throws {
        #expect(try pager(json).cycleContent == false)
    }

    @Test("A single child is never cycled", arguments: [
        Json(##"{"type":"pager","cycle_content":true,"content":[{"type":"text","string_id":"1"}]}"##),
        Json(##"{"type":"pager","cycle_content":false,"content":[{"type":"text","string_id":"1"}]}"##),
    ])
    func singleChild(json: Json) throws {
        #expect(try pager(json).cycleContent == false)
    }

    @Test("With several children cycle_content is read as given", arguments: [
        (Json(##"{"type":"pager","cycle_content":true,"content":[{"type":"text","string_id":"1"},{"type":"text","string_id":"2"}]}"##), true),
        (Json(##"{"type":"pager","cycle_content":false,"content":[{"type":"text","string_id":"1"},{"type":"text","string_id":"2"}]}"##), false),
    ])
    func severalChildren(json: Json, expected: Bool) throws {
        #expect(try pager(json).cycleContent == expected)
    }

    private func pager(_ json: Json) throws -> VC.Pager {
        let configuration = try DecoratorClipFixtures.configuration(content: json)
        let screen = try #require(configuration.screens["main"])
        guard case let .pager(pager, _) = screen.poolElements[screen.content] else {
            throw TestError.expectedPager
        }
        return pager
    }

    enum TestError: Error {
        case expectedPager
    }
}
