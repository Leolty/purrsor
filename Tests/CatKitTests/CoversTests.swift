import CatKit
import CoreGraphics
import Testing

@Suite struct CoversTests {
    private let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    private let dialog = CGRect(x: 647, y: 245, width: 434, height: 186)
    private let pointerLayer = 2_147_483_630

    private func covers(_ frame: CGRect, layer: Int = 1000, alpha: Double = 1, isOurs: Bool = false) -> Covers {
        var c = Covers()
        c.found([.init(layer: layer, alpha: alpha, frame: frame, isOurs: isOurs)], displays: [screen], pointerLayer: pointerLayer)
        return c
    }

    @Test func aPasswordDialogCoversOnlyWhereItIs() {
        let c = covers(dialog)
        #expect(c.contain(CGPoint(x: 800, y: 300)))
        #expect(!c.contain(CGPoint(x: 600, y: 300)))
    }

    @Test func itsLayerDoesNotMatter() { #expect(covers(dialog, layer: 8).contain(CGPoint(x: 800, y: 300))) }

    @Test func thePointerAndThePrivacyDotsDoNotCount() {
        #expect(covers(CGRect(x: 700, y: 300, width: 29, height: 41), layer: pointerLayer).isEmpty)
    }

    @Test func whatCannotBeSeenDoesNotCount() {
        #expect(covers(dialog, alpha: 0).isEmpty)
        #expect(covers(screen).isEmpty)
        #expect(covers(dialog, isOurs: true).isEmpty)
    }

    @Test func theCatComesBackWhenItCloses() {
        var c = covers(dialog)
        c.found([], displays: [screen], pointerLayer: pointerLayer)
        #expect(!c.contain(CGPoint(x: 800, y: 300)))
    }

    @Test func itLooksMoreOftenWhileTheMouseMoves() {
        var c = Covers()
        func look(_ t: Double) -> Bool {
            guard c.shouldLook(at: t) else { return false }
            c.found([], displays: [], pointerLayer: pointerLayer)
            return true
        }
        #expect(look(10))
        #expect(!look(10.5))
        #expect(look(11.1))
        c.moved()
        #expect(!look(11.2))
        #expect(look(11.4))
    }

    @Test func itAsksOnlyOnceAtATime() {
        var c = Covers()
        let first = c.shouldLook(at: 1), second = c.shouldLook(at: 9)
        #expect(first && !second)
    }
}
