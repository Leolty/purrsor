import CatKit
import simd
import Testing

@Suite struct MouseButtons {
    private typealias Presses = Buttons.Presses

    private func names(_ events: [Cat.Event]) -> [String] { events.map { "\($0)" } }

    @Test func nothingHappensByItself() {
        var buttons = Buttons(Presses(left: 7, right: 3))
        #expect(buttons.update(Presses(left: 7, right: 3), isAnyDown: false).isEmpty)
    }

    @Test func aSlowClickIsPressedAndLaterReleased() {
        var buttons = Buttons(Presses())
        #expect(names(buttons.update(Presses(left: 1), isAnyDown: true)) == ["press(CatKit.Cat.Paw.left)"])
        #expect(buttons.update(Presses(left: 1), isAnyDown: true).isEmpty)
        #expect(names(buttons.update(Presses(left: 1), isAnyDown: false)) == ["release"])
        #expect(buttons.update(Presses(left: 1), isAnyDown: false).isEmpty)
    }

    @Test func aClickBetweenTwoFramesIsReleasedAtOnce() {
        for (presses, paw) in [(Presses(left: 1), "left"), (Presses(right: 1), "right"), (Presses(other: 1), "both")] {
            var buttons = Buttons(Presses())
            #expect(names(buttons.update(presses, isAnyDown: false)) == ["press(CatKit.Cat.Paw.\(paw))", "release"])
            #expect(buttons.update(presses, isAnyDown: false).isEmpty)
        }
    }

    @Test func onlyTheLastButtonReleases() {
        var buttons = Buttons(Presses())
        _ = buttons.update(Presses(left: 1), isAnyDown: true)
        #expect(names(buttons.update(Presses(left: 1, right: 1), isAnyDown: true)) == ["press(CatKit.Cat.Paw.right)"])
        #expect(buttons.update(Presses(left: 1, right: 1), isAnyDown: true).isEmpty)
        #expect(names(buttons.update(Presses(left: 1, right: 1), isAnyDown: false)) == ["release"])
    }

    /// Whether the cat believes that something is being dragged, when the pointer moves after a click.
    private func drags(isDownWhileMoving: Bool) -> Bool {
        var cat = Cat(at: Vec2(400, 400)), buttons = Buttons(Presses())
        for event in buttons.update(Presses(left: 1), isAnyDown: isDownWhileMoving) { cat.handle(event) }
        var has = false
        for i in 1...60 {
            cat.step(1 / 60, pointer: Vec2(400 + Float(i) * 6, 400))
            has = has || cat.isDragging
        }
        return has
    }

    @Test func movingAfterAQuickClickIsNotADrag() {
        #expect(!drags(isDownWhileMoving: false))
        #expect(drags(isDownWhileMoving: true))
    }
}
