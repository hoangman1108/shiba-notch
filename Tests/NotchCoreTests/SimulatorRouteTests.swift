import Foundation
import Synchronization
import Testing

@testable import NotchCore

private final class TakenLog: Sendable {
    let entries = Mutex<[String]>([])
}

private func route(
    _ fake: FakeSimctl, installed: Bool = true, shown: String? = nil,
    taken: TakenLog = TakenLog()
) -> SimulatorRoute {
    SimulatorRoute(
        simctl: Simctl(runner: fake), isInstalled: { installed }, shownDevice: { shown },
        taken: { device, file in
            taken.entries.withLock { $0.append("\(device.name) \(file.path)") }
        })
}

private func body(_ path: String) -> Data {
    Data(#"{"path":"\#(path)"}"#.utf8)
}

private func error(of response: HTTPResponse) -> String? {
    let object = try? JSONSerialization.jsonObject(with: response.body) as? [String: String]
    return object?["error"]
}

private let folder = FileManager.default.temporaryDirectory.path

@Suite struct SimulatorRouteTests {
    @Test func savesTheShownDeviceAndAnswersWithItsName() async throws {
        let fake = FakeSimctl { args in args.first == "list" ? SimctlFixtures.devices : "" }
        let taken = TakenLog()
        let shown = "8E0A3814-B1C8-4F50-9CD4-9C5975E1C6B8"
        let response = await route(fake, shown: shown, taken: taken)
            .handle(body: body("\(folder)/shot.png"))
        #expect(response.status == 200)
        let object = try JSONSerialization.jsonObject(with: response.body)
        let reply = try #require(object as? [String: String])
        #expect(reply["device"] == "iPhone 17e")
        #expect(reply["udid"] == shown)
        #expect(fake.recorded.last
            == ["io", shown, "screenshot", "--type=png", "\(folder)/shot.png"])
        #expect(taken.entries.withLock { $0 } == ["iPhone 17e \(folder)/shot.png"])
    }

    @Test func noBootedDeviceIsAConflict() async {
        let fake = FakeSimctl { _ in SimctlFixtures.noneBooted }
        let response = await route(fake).handle(body: body("\(folder)/shot.png"))
        #expect(response.status == 409)
        #expect(error(of: response) == "No simulator is running.")
    }

    @Test func missingXcodeRunsNothing() async {
        let fake = FakeSimctl { _ in SimctlFixtures.devices }
        let response = await route(fake, installed: false).handle(body: body("\(folder)/s.png"))
        #expect(response.status == 503)
        #expect(error(of: response)?.contains("Xcode") == true)
        #expect(fake.recorded.isEmpty)
    }

    @Test(arguments: ["relative.png", "/tmp/shot.jpg", "/no/such/folder/shot.png"])
    func refusesPathsItCannotWrite(path: String) async {
        let fake = FakeSimctl { _ in SimctlFixtures.devices }
        let response = await route(fake).handle(body: body(path))
        #expect(response.status == 400)
        #expect(fake.recorded.isEmpty)
    }

    @Test func refusesABodyWithoutAPath() async {
        let response = await route(FakeSimctl { _ in "" }).handle(body: Data("{}".utf8))
        #expect(response.status == 400)
    }
}
