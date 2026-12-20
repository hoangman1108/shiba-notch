import Foundation
import Testing

@testable import NotchCore

struct AvatarThemeTests {
    @Test(arguments: [
        (AgentPhase.working, "rabbit-run", "shiba-run"),
        (.waitingForApproval, "cat-plead", "shiba-leash"),
        (.needsInput, "shiba-ask", "shiba-ask"),
        (.idle, "otter-sleep", "shiba-sleep"),
        (.ended, "otter-sleep", "shiba-sleep"),
    ])
    func everyPhaseHasASprite(phase: AgentPhase, zoo: String, shiba: String) {
        #expect(AvatarTheme.zoo.sprite(for: phase).name == zoo)
        #expect(AvatarTheme.shibapawpaw.sprite(for: phase).name == shiba)
    }

    @Test(arguments: FinishedMood.allCases)
    func onlyZooFollowsTheFinishedMood(mood: FinishedMood) {
        #expect(AvatarTheme.zoo.finishedSprite(mood: mood) == mood.sprite)
        #expect(AvatarTheme.shibapawpaw.finishedSprite(mood: mood).name == "shiba-horn")
    }

    @Test func shibapawpawUsesOnlyShibas() {
        let theme = AvatarTheme.shibapawpaw
        let sprites = [theme.failingCISprite, theme.runner, theme.carousel]
            + [true, false].compactMap { theme.circleSprite(working: 3, isBeer: $0) }
        #expect(sprites.count == 5)
        #expect(sprites.allSatisfy { $0.name.hasPrefix("shiba-") })
    }

    @Test func onlyShibapawpawCirclesItsDrinkAndOnlyFromThreeAgents() {
        #expect(AvatarTheme.zoo.circleSprite(working: 9, isBeer: true) == nil)
        #expect(AvatarTheme.shibapawpaw.circleSprite(working: 2, isBeer: true) == nil)
        #expect(AvatarTheme.shibapawpaw.circleSprite(working: 3, isBeer: true)?.name
            == "shiba-circle-beer")
        #expect(AvatarTheme.shibapawpaw.circleSprite(working: 4, isBeer: false)?.name
            == "shiba-circle-matcha")
    }

    @Test func theWingDrawsASymbolWhereTheThemeHasNoArt() {
        #expect(AvatarTheme.zoo.wingSprite(for: .done(count: 1)) == nil)
        #expect(AvatarTheme.shibapawpaw.wingSprite(for: .done(count: 1))?.name == "shiba-horn")
        #expect(AvatarTheme.zoo.wingSprite(for: .failingCI(count: 1))?.name == "chili-pepper")
        #expect(AvatarTheme.shibapawpaw.wingSprite(for: .shelf(count: 1)) == nil)
        #expect(AvatarTheme.zoo.wingSprite(for: nil) == nil)
    }

    @Test func anUnknownStoredThemeFallsBackToZoo() throws {
        let suite = "AvatarThemeTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(AvatarTheme.stored(in: defaults) == .zoo)
        defaults.set("aquarium", forKey: AvatarTheme.defaultsKey)
        #expect(AvatarTheme.stored(in: defaults) == .zoo)
        defaults.set("shibapawpaw", forKey: AvatarTheme.defaultsKey)
        #expect(AvatarTheme.stored(in: defaults) == .shibapawpaw)
    }
}
