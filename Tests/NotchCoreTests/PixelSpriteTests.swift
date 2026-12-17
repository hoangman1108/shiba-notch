import Testing
@testable import NotchCore

struct PixelSpriteTests {
    @Test(arguments: PixelSprite.all)
    func everyFrameIsSquareAndUsesOnlyPaletteKeys(sprite: PixelSprite) {
        #expect(!sprite.frames.isEmpty)
        #expect(sprite.fps > 0)
        let allowed = Set(sprite.palette.keys).union([PixelSprite.transparent])
        for (index, frame) in sprite.frames.enumerated() {
            #expect(frame.count == sprite.size, "\(sprite.name) frame \(index) height")
            for row in frame {
                #expect(row.count == sprite.size, "\(sprite.name) frame \(index) row \(row)")
                #expect(Set(row).isSubset(of: allowed), "\(sprite.name) frame \(index) row \(row)")
            }
        }
    }

    @Test func noPaletteColorIsPureBlackBecauseThePanelIsPureBlack() {
        for (key, color) in PixelSprite.palette {
            #expect(color != PixelColor(0x000000), "palette key \(key)")
        }
    }

    @Test(arguments: [
        (AgentPhase.working, "rabbit-run"),
        (.waitingForApproval, "cat-plead"),
        (.needsInput, "shiba-ask"),
        (.idle, "otter-sleep"),
        (.ended, "otter-sleep"),
    ])
    func everyPhaseHasASprite(phase: AgentPhase, name: String) {
        #expect(phase.sprite.name == name)
    }

    @Test func frameIndexLoopsAtTheSpriteRate() {
        let rabbit = PixelSprite.rabbitRun
        #expect(rabbit.frameIndex(at: 0) == 0)
        #expect(rabbit.frameIndex(at: 1 / rabbit.fps) == 1)
        #expect(rabbit.frameIndex(at: Double(rabbit.frames.count) / rabbit.fps) == 0)
        #expect(rabbit.frameIndex(at: -1 / rabbit.fps) == rabbit.frames.count - 1)
    }

    @Test func singleFrameSpritesStayOnFrameZero() {
        let still = PixelSprite(name: "still", size: 1, fps: 3, frames: [["."]])
        #expect(still.frameIndex(at: 123.4) == 0)
    }
}
