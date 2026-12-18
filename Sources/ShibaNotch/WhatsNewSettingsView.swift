import AppKit
import NotchCore
import SwiftUI

struct WhatsNewSettingsView: View {
    var body: some View {
        Form {
            ForEach(Changelog.days, id: \.isoDate) { day in
                Section(Self.heading(day)) {
                    ForEach(day.entries, id: \.text) { entry in
                        row(entry)
                    }
                }
            }
            Section {
                Link("All changes on GitHub", destination: Changelog.repository
                    .appendingPathComponent("pulls")
                    .appending(queryItems: [URLQueryItem(name: "q", value: "is:pr is:merged")]))
                    .background(ThinScroller())
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ entry: Changelog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let number = entry.pullRequest {
                    Link("#\(number)", destination: Changelog.pullRequestURL(number))
                        .font(.caption.monospacedDigit())
                        .help("Open PR #\(number) on GitHub")
                }
            }
            if let media = entry.media { picture(media) }
        }
    }

    @ViewBuilder
    private func picture(_ media: Changelog.Media) -> some View {
        switch media {
        case .sprite(let sprite):
            PixelSpriteView(sprite: sprite, isAnimating: true)
                .frame(width: 48, height: 48)
                .background(Theme.notchBackground, in: .rect(cornerRadius: 8))
                .accessibilityHidden(true)
        case .screenshot(let name):
            // A `swift build` binary has no bundle Resources; its rows show text only.
            if let image = Self.screenshot(named: name) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
        }
    }

    private static func screenshot(named name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "WhatsNew")
            .flatMap(NSImage.init(contentsOf:))
    }

    private static func heading(_ day: Changelog.Day) -> String {
        day.date?.formatted(date: .long, time: .omitted) ?? day.isoDate
    }
}
