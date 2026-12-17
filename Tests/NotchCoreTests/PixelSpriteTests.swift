import Testing
@testable import NotchCore

struct PixelSpriteTests {
    @Test(arguments: PixelSprite.all)
    func everyFrameMatchesItsSizeAndUsesOnlyPaletteKeys(sprite: PixelSprite) {
        #expect(!sprite.frames.isEmpty)
        #expect(sprite.fps > 0)
        let allowed = Set(sprite.palette.keys).union([PixelSprite.transparent])
        for (index, frame) in sprite.frames.enumerated() {
            #expect(frame.count == sprite.height, "\(sprite.name) frame \(index) height")
            for row in frame {
                #expect(row.count == sprite.width, "\(sprite.name) frame \(index) row \(row)")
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

    @Test(arguments: [(FinishedMood.bright, "lily-bloom"), (.dark, "martini-olive")])
    func everyFinishedMoodHasAHalftoneSprite(mood: FinishedMood, name: String) {
        #expect(mood.sprite.name == name)
        #expect(!mood.sprite.halftone.isEmpty)
    }

    @Test func frameIndexLoopsAtTheSpriteRate() {
        let rabbit = PixelSprite.rabbitRun
        #expect(rabbit.frameIndex(at: 0) == 0)
        #expect(rabbit.frameIndex(at: 1 / rabbit.fps) == 1)
        #expect(rabbit.frameIndex(at: Double(rabbit.frames.count) / rabbit.fps) == 0)
        #expect(rabbit.frameIndex(at: -1 / rabbit.fps) == rabbit.frames.count - 1)
    }

    @Test func theHorsesAreEveryDotWhite() {
        let horses = PixelSprite.horseCarousel
        #expect(horses.palette[PixelSprite.dotKey] == PixelColor(0xFFFFFF))
        for index in horses.frames.indices {
            let ink = horses.frames[index].joined().count { $0 != PixelSprite.transparent }
            let outline = horses.outline(of: index).joined()
            #expect(outline.count { $0 == PixelSprite.dotKey } == ink, "frame \(index)")
            #expect(Set(outline).isSubset(of: [PixelSprite.dotKey, PixelSprite.transparent]))
        }
    }

    @Test func rowsCutsPiecesBackIntoRowsOfTheGivenWidth() {
        #expect(PixelSprite.rows(width: 3, ["abcd", "ef"]) == ["abc", "def"])
        #expect(PixelSprite.rows(width: 2, ["ab"]) == ["ab"])
    }

    @Test func singleFrameSpritesStayOnFrameZero() {
        let still = PixelSprite(name: "still", width: 1, height: 1, fps: 3, frames: [["."]])
        #expect(still.frameIndex(at: 123.4) == 0)
    }
}

struct PixelOutlineTests {
    private func outline(_ rows: [String]) -> [String] {
        PixelSprite(name: "t", width: rows[0].count, height: rows.count, fps: 1, frames: [rows])
            .outline(of: 0)
    }

    @Test func fillsDropOutAndTheSilhouetteEdgeBecomesDots() {
        #expect(outline(["WWW", "WWW", "WWW"]) == ["SSS", "S.S", "SSS"])
    }

    @Test func drawnLinesBecomeDotsAndEyesStaySolidInsideTheFill() {
        #expect(outline(["WWWWW", "WKWEW", "WWWWW"]) == ["SSSSS", "SS.ES", "SSSSS"])
    }

    @Test func accentsKeepTheirColorAndTransparencyStays() {
        #expect(outline([".Z.", "VVV", "..."]) == [".Z.", "VVV", "..."])
        #expect(outline(["WWW", "WPW", "WWW"]) == ["SSS", "SPS", "SSS"])
    }

    @Test(arguments: PixelSprite.all)
    func everyOutlineFrameUsesOnlyDotsAccentsAndTransparency(sprite: PixelSprite) {
        let allowed: Set<Character> = ["S", "E", "Z", "V", "P", PixelSprite.transparent]
        for index in sprite.frames.indices {
            let frame = sprite.outline(of: index)
            #expect(frame.count == sprite.height)
            #expect(frame.allSatisfy { Set($0).isSubset(of: allowed) }, "\(sprite.name) \(index)")
        }
    }
}
