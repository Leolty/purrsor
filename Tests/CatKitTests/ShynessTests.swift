import CatKit
import Testing

@Suite struct ShynessTests {
    /// Runs through a stretch of time at 60 frames per second.
    private func pass(_ s: inout Shyness, from start: Double, to end: Double, keys: Bool = false, tool: Bool = false) {
        for t in stride(from: start, to: end, by: 1 / 60) { s.notice(keys: keys, tool: tool, at: t) }
    }

    @Test func aPictureOfEverythingLeavesTheCatOut() {
        var s = Shyness()
        #expect(!s.isUnseen(at: 0))
        s.notice(keys: true, tool: false, at: 1)
        #expect(s.isUnseen(at: 1), "it has to be quick")
        #expect(s.isUnseen(at: 2), "the picture is taken a moment after the keys")
        #expect(!s.isGone(at: 2), "it can still be seen on the screen")
        #expect(!s.isUnseen(at: 3))
    }

    @Test func makesWayWhileSomebodyChooses() {
        var s = Shyness()
        pass(&s, from: 0, to: 0.3, keys: true)
        #expect(!s.isGone(at: 0.3))
        pass(&s, from: 0.3, to: 20, tool: true)
        #expect(s.isGone(at: 20.3), "the picture is taken when the button is released")
        #expect(!s.isGone(at: 21))
        #expect(!s.isUnseen(at: 21))
    }
}
