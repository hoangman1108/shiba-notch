#if DEBUG
import Foundation
import NotchCore
import SwiftUI

/// The README's Simulator tab: made-up `simctl` answers and a drawn app screen, so the image
/// never shows a real device or app.
@MainActor
enum SimulatorShot {
    static func model() -> SimulatorModel {
        let model = SimulatorModel(simctl: Simctl(runner: StagedSimctl()), isInstalled: true)
        let screen = ImageRenderer(content: AcmeNotesScreen())
        screen.scale = 2
        if let frame = screen.cgImage {
            model.mirror.stage(frame: frame, screenSize: CGSize(width: 1206, height: 2622))
        }
        model.deepLink = "acme://notes/42"
        return model
    }
}

private struct StagedSimctl: CommandRunner {
    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        Data(answer(Array(arguments.dropFirst())).utf8)
    }

    private func answer(_ arguments: [String]) -> String {
        switch arguments.first {
        case "list": Self.devices
        case "listapps": Self.apps
        case "ui": "dark"
        case "status_bar": "Current Status Bar Overrides:\n====\nTime: 09:41\n"
        default: ""
        }
    }

    private static let devices = """
        {"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-26-5":[
          {"udid":"A1","isAvailable":true,"state":"Booted","name":"iPhone 17 Pro"},
          {"udid":"A2","isAvailable":true,"state":"Shutdown","name":"iPad Air 11-inch"}]}}
        """

    private static let apps = """
        {
          "dev.acme.notes" = { ApplicationType = User; CFBundleDisplayName = "Acme Notes"; };
          "dev.acme.field" = { ApplicationType = User; CFBundleDisplayName = "Field Log"; };
          "dev.acme.pantry" = { ApplicationType = User; CFBundleDisplayName = Pantry; };
          "com.apple.mobilesafari" = { ApplicationType = System; CFBundleDisplayName = Safari; };
        }
        """
}

/// A dark notes list at the device's point size.
private struct AcmeNotesScreen: View {
    private let notes = [
        ("Launch checklist", "Ship the dark icon, then the App Store text", "9:12"),
        ("Standup", "API retries are in; review the paging PR", "8:40"),
        ("Groceries", "Oat milk, limes, coffee beans", "Yesterday"),
        ("Trip to Da Lat", "Book the bus, pack a jacket", "Tuesday"),
        ("Ideas", "A widget that shows today's first note", "Monday"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("9:41").font(.system(size: 17, weight: .semibold))
                Spacer()
                Image(systemName: "cellularbars")
                Image(systemName: "wifi")
                Image(systemName: "battery.100percent.bolt")
            }
            .padding(.horizontal, 32)
            .frame(height: 54)
            Text("Notes").font(.system(size: 34, weight: .bold)).padding(.horizontal, 20)
            Label("Search", systemImage: "magnifyingglass")
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                .padding(.horizontal, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.12)))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(notes, id: \.0) { note in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(note.0).font(.system(size: 17, weight: .semibold))
                        Text("\(note.2)  \(note.1)")
                            .font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    Divider().padding(.leading, 16)
                }
            }
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(white: 0.11)))
            .padding(.horizontal, 16)
            Spacer()
            Image(systemName: "square.and.pencil")
                .font(.system(size: 22))
                .foregroundStyle(.yellow)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(28)
        }
        .foregroundStyle(.white)
        .frame(width: 402, height: 874)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
    }
}
#endif
