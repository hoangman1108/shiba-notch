import NotchCore
import Testing

@Suite struct HoverHoldTests {
    private func answers(openedInside: Bool, then samples: [Bool]) -> [Bool] {
        var hold = HoverHold(pointerInside: openedInside)
        return samples.map { hold.shouldClose(pointerInside: $0) }
    }

    @Test func staysOpenWhileThePointerIsInside() {
        #expect(answers(openedInside: true, then: [true, true]) == [false, false])
    }

    @Test func closesOnceThePointerIsOutside() {
        #expect(answers(openedInside: true, then: [true, false]) == [false, true])
    }

    @Test func openedWithThePointerElsewhereWaitsForAVisit() {
        #expect(
            answers(openedInside: false, then: [false, true, false]) == [false, false, true])
    }
}
