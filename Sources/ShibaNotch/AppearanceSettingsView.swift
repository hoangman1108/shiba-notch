import NotchCore
import SwiftUI

struct AppearanceSettingsView: View {
    @AppStorage(MenuBarIcon.defaultsKey) private var menuBarIcon: MenuBarIcon = .shiba
    @AppStorage(AvatarTheme.defaultsKey) private var theme: AvatarTheme = .zoo
    @AppStorage(AvatarStyle.defaultsKey) private var avatarStyle: AvatarStyle = .pixel
    @AppStorage(FinishedMood.defaultsKey) private var finishedMood: FinishedMood = .dark
    @AppStorage(HeaderDrink.beerFromKey) private var beerFrom = HeaderDrink.defaultBeerFrom
    @AppStorage(HeaderDrink.beerUntilKey) private var beerUntil = HeaderDrink.defaultBeerUntil

    private static let previewPhases: [AgentPhase] = [
        .idle, .working, .waitingForApproval, .needsInput,
    ]

    var body: some View {
        Form {
            Section("Menu bar") {
                Picker("Icon", selection: $menuBarIcon) {
                    ForEach(MenuBarIcon.allCases, id: \.self) { icon in
                        Image(nsImage: icon.image)
                            .accessibilityLabel(icon.label)
                            .tag(icon)
                    }
                }
                .pickerStyle(.segmented)
                .background(ThinScroller())
            }
            Section("Avatars") {
                Picker("Theme", selection: $theme) {
                    Text("Zoo").tag(AvatarTheme.zoo)
                    Text("Shibapawpaw").tag(AvatarTheme.shibapawpaw)
                }
                .pickerStyle(.segmented)
                Picker("Style", selection: $avatarStyle) {
                    Text("Pixel").tag(AvatarStyle.pixel)
                    Text("Dots").tag(AvatarStyle.dots)
                }
                .pickerStyle(.segmented)
                avatarPreview
            }
            // Shibapawpaw always blows the trumpet, so the mood would change nothing.
            if theme == .zoo {
                Section("Finished") {
                    Picker("Mood", selection: $finishedMood) {
                        Text("Dark · martini").tag(FinishedMood.dark)
                        Text("Bright · lily").tag(FinishedMood.bright)
                    }
                    .pickerStyle(.segmented)
                    finishedPreview
                }
            }
            Section("Header drink") {
                hourPicker("Beer from", selection: $beerFrom)
                hourPicker("Matcha from", selection: $beerUntil)
                Text(beerFrom == beerUntil
                    ? "Matcha all day."
                    : "Beer from \(Self.hourLabel(beerFrom)) until \(Self.hourLabel(beerUntil)), "
                        + "matcha the rest of the day.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var avatarPreview: some View {
        HStack(spacing: 20) {
            ForEach(Self.previewPhases, id: \.self) { phase in
                VStack(spacing: 6) {
                    PixelSpriteView(
                        sprite: theme.sprite(for: phase), playback: .loop, style: avatarStyle)
                        .frame(width: 48, height: 48)
                        .background(Theme.notchBackground, in: .rect(cornerRadius: 8))
                        .accessibilityHidden(true)
                    Text(phase.label).font(.caption)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func hourPicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(0..<24, id: \.self) { hour in
                Text(Self.hourLabel(hour)).tag(hour)
            }
        }
    }

    /// "4 PM" or "16:00", following the user's clock setting.
    private static func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now)
        return date?.formatted(date: .omitted, time: .shortened) ?? "\(hour):00"
    }

    private var finishedPreview: some View {
        HStack(spacing: 20) {
            ForEach(FinishedMood.allCases, id: \.self) { mood in
                PixelSpriteView(sprite: mood.sprite, playback: .loop, style: avatarStyle)
                    .frame(width: 48, height: 48)
                    .background(Theme.notchBackground, in: .rect(cornerRadius: 8))
                    .opacity(mood == finishedMood ? 1 : 0.4)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
