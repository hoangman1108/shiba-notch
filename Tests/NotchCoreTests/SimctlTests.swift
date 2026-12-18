import Foundation
import Synchronization
import Testing

@testable import NotchCore

/// Answers `xcrun simctl …` by its arguments after `simctl`, and records each call.
final class FakeSimctl: CommandRunner {
    let calls = Mutex<[[String]]>([])
    private let respond: @Sendable ([String]) throws -> String

    init(_ respond: @escaping @Sendable ([String]) throws -> String) {
        self.respond = respond
    }

    var recorded: [[String]] { calls.withLock { $0 } }

    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        #expect(executable == Simctl.xcrun)
        #expect(arguments.first == "simctl")
        let rest = Array(arguments.dropFirst())
        calls.withLock { $0.append(rest) }
        return Data(try respond(rest).utf8)
    }
}

enum SimctlFixtures {
    /// `simctl list devices -j` with one booted iPhone, trimmed from a real run (Xcode 26.6).
    static let devices = #"""
    {
      "devices" : {
        "com.apple.CoreSimulator.SimRuntime.iOS-26-5" : [
          {
            "lastBootedAt" : "2026-12-18T11:10:34Z",
            "udid" : "8E0A3814-B1C8-4F50-9CD4-9C5975E1C6B8",
            "isAvailable" : true,
            "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-17e",
            "state" : "Booted",
            "name" : "iPhone 17e"
          },
          {
            "udid" : "A8770E08-DBC0-4E5F-947E-964E7B8596A3",
            "isAvailable" : true,
            "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-Air",
            "state" : "Shutdown",
            "name" : "iPhone Air"
          },
          {
            "udid" : "5D1D7C2A-0000-0000-0000-000000000000",
            "isAvailable" : false,
            "availabilityError" : "runtime profile not found",
            "state" : "Shutdown",
            "name" : "iPhone Gone"
          }
        ],
        "com.apple.CoreSimulator.SimRuntime.iOS-18-6" : [
          {
            "udid" : "B1B1B1B1-0000-0000-0000-000000000000",
            "isAvailable" : true,
            "state" : "Shutdown",
            "name" : "iPhone 16"
          }
        ],
        "com.apple.CoreSimulator.SimRuntime.watchOS-26-5" : [
          {
            "udid" : "C2C2C2C2-0000-0000-0000-000000000000",
            "isAvailable" : true,
            "state" : "Booted",
            "name" : "Apple Watch Series 11"
          }
        ]
      }
    }
    """#

    static let noneBooted = #"""
    {"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-26-5":[
      {"udid":"A8770E08","isAvailable":true,"state":"Shutdown","name":"iPhone Air"}]}}
    """#

    /// `simctl listapps`: one real system entry (trimmed) and a user app in the same shape.
    static let listapps = #"""
    {
        "com.apple.DocumentsApp" =     {
            ApplicationType = System;
            CFBundleDisplayName = Files;
            CFBundleExecutable = Files;
            CFBundleIdentifier = "com.apple.DocumentsApp";
            CFBundleName = Files;
            CFBundleVersion = "367.5.1";
            Path = "/Library/Developer/CoreSimulator/Volumes/iOS_23F77/Files.app";
            SBAppTags =         (
            );
        };
        "dev.acme.notes" =     {
            ApplicationType = User;
            CFBundleDisplayName = "Acme Notes";
            CFBundleIdentifier = "dev.acme.notes";
            CFBundleName = AcmeNotes;
            GroupContainers =         {
            };
        };
        "dev.acme.bare" =     {
            ApplicationType = User;
            CFBundleIdentifier = "dev.acme.bare";
            CFBundleName = Bare;
        };
    }
    """#

    static let statusBarClock = """
        Current Status Bar Overrides:
        =============================
        Time: 09:41
        """

    static let statusBarEmpty = """
        Current Status Bar Overrides:
        =============================
        """

    static let noHandlerStderr = """
        An error was encountered processing the command \
        (domain=LSApplicationWorkspaceErrorDomain, code=115):
        Simulator device failed to open myapp://nothing.
        Underlying error (domain=LSApplicationWorkspaceErrorDomain, code=115):
        \tThe operation couldn’t be completed. (LSApplicationWorkspaceErrorDomain error 115.)
        """
}

struct SimctlParsingTests {
    @Test func devicesKeepAvailableIOSOnesBootedFirstThenNewestRuntime() throws {
        let devices = try SimctlParser.devices(Data(SimctlFixtures.devices.utf8))
        #expect(devices.map(\.name) == ["iPhone 17e", "iPhone Air", "iPhone 16"])
        #expect(devices.map(\.runtime) == ["iOS 26.5", "iOS 26.5", "iOS 18.6"])
        #expect(devices.map(\.isBooted) == [true, false, false])
    }

    @Test func runtimeKeysBecomeReadableNames() {
        #expect(SimctlParser.runtimeName("com.apple.CoreSimulator.SimRuntime.iOS-26-5")
            == "iOS 26.5")
        #expect(SimctlParser.runtimeName("com.apple.CoreSimulator.SimRuntime.iOS-18-6-1")
            == "iOS 18.6.1")
        #expect(SimctlParser.runtimeName("garbage") == nil)
    }

    @Test func devicesRejectOutputThatIsNotTheList() {
        #expect(throws: DecodingError.self) {
            try SimctlParser.devices(Data("No devices\n".utf8))
        }
    }

    @Test func userAppsAreTheUserTypeByDisplayName() throws {
        let apps = try SimctlParser.userApps(Data(SimctlFixtures.listapps.utf8))
        #expect(apps == [
            SimApp(bundleID: "dev.acme.notes", name: "Acme Notes"),
            SimApp(bundleID: "dev.acme.bare", name: "Bare"),
        ])
    }

    @Test func userAppsRejectAPlistThatIsNotAnAppList() {
        #expect(throws: SimctlError.self) {
            try SimctlParser.userApps(Data("(one, two)".utf8))
        }
    }

    @Test func appearanceReadsLightDarkAndNothingElse() {
        #expect(SimctlParser.appearance(Data("light\n".utf8)) == .light)
        #expect(SimctlParser.appearance(Data("dark\n".utf8)) == .dark)
        #expect(SimctlParser.appearance(Data("unknown\n".utf8)) == nil)
    }

    @Test func clockOverrideShowsAsATimeLine() {
        #expect(SimctlParser.hasClockOverride(Data(SimctlFixtures.statusBarClock.utf8)))
        #expect(!SimctlParser.hasClockOverride(Data(SimctlFixtures.statusBarEmpty.utf8)))
    }
}

struct SimctlCommandTests {
    @Test func bootedDeviceKeepsThePreferredOneWhileItRuns() async throws {
        let simctl = Simctl(runner: FakeSimctl { _ in SimctlFixtures.devices })
        let device = try await simctl.bootedDevice(preferring: "gone")
        #expect(device.name == "iPhone 17e")
    }

    @Test func noBootedDeviceIsItsOwnError() async {
        let simctl = Simctl(runner: FakeSimctl { _ in SimctlFixtures.noneBooted })
        await #expect(throws: SimctlError.noBootedDevice) {
            try await simctl.bootedDevice(preferring: nil)
        }
    }

    @Test func missingXcrunMeansXcodeIsMissing() async {
        let simctl = Simctl(runner: FakeSimctl { arguments in
            throw ProcessRunnerError.launchFailed(
                command: arguments.joined(separator: " "), reason: "No such file")
        })
        await #expect(throws: SimctlError.xcodeMissing) { try await simctl.devices() }
    }

    /// Command Line Tools without Xcode: xcrun runs but has no simctl (exit 72, real stderr).
    @Test func xcrunWithoutSimctlMeansXcodeIsMissing() async {
        let simctl = Simctl(runner: FakeSimctl { _ in
            throw ProcessRunnerError.nonZeroExit(
                command: "xcrun simctl", code: 72,
                stderr: #"xcrun: error: unable to find utility "simctl", not a developer tool"#)
        })
        await #expect(throws: SimctlError.xcodeMissing) { try await simctl.devices() }
    }

    @Test func openURLWithNoHandlerNamesTheScheme() async {
        let simctl = Simctl(runner: FakeSimctl { _ in
            throw ProcessRunnerError.nonZeroExit(
                command: "xcrun simctl openurl", code: 115,
                stderr: SimctlFixtures.noHandlerStderr)
        })
        await #expect(throws: SimctlError.noHandler("myapp://nothing")) {
            try await simctl.openURL("U", "myapp://nothing")
        }
        #expect(SimctlError.noHandler("myapp://nothing").localizedDescription
            == "No app handles myapp://")
    }

    @Test func otherFailuresKeepSimctlsMostSpecificLine() async {
        let simctl = Simctl(runner: FakeSimctl { _ in
            throw ProcessRunnerError.nonZeroExit(
                command: "xcrun simctl launch", code: 4,
                stderr: """
                    An error was encountered processing the command (code=4):
                    Simulator device failed to launch com.acme.gone.
                    Underlying error (domain=FBSOpenApplicationServiceErrorDomain, code=4):
                    \tThe request to open "com.acme.gone" failed.
                    """)
        })
        await #expect(throws: SimctlError.failed(
            "Simulator device failed to launch com.acme.gone.")
        ) {
            try await simctl.launch("U", bundleID: "com.acme.gone")
        }
    }

    @Test func controlsNameTheirDeviceAndArguments() async throws {
        let fake = FakeSimctl { _ in "" }
        let simctl = Simctl(runner: fake)
        try await simctl.setAppearance("U", .dark)
        try await simctl.overrideClock("U")
        try await simctl.clearStatusBar("U")
        try await simctl.openURL("U", "https://example.com")
        try await simctl.screenshot("U", to: URL(filePath: "/tmp/s.jpeg"), type: "jpeg")
        #expect(fake.recorded == [
            ["ui", "U", "appearance", "dark"],
            ["status_bar", "U", "override", "--time", "9:41", "--batteryState", "charged",
             "--batteryLevel", "100", "--cellularBars", "4", "--wifiBars", "3"],
            ["status_bar", "U", "clear"],
            ["openurl", "U", "https://example.com"],
            ["io", "U", "screenshot", "--type=jpeg", "/tmp/s.jpeg"],
        ])
    }

    @Test func installedMeansSimctlInTheSelectedDeveloperFolder() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("dev-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bin = folder.appendingPathComponent("usr/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let missingLink = folder.appendingPathComponent("no-link").path
        #expect(!Simctl.isInstalled(
            environment: ["DEVELOPER_DIR": folder.path], selectedLink: missingLink))
        let simctl = bin.appendingPathComponent("simctl")
        try Data().write(to: simctl)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: simctl.path)
        #expect(Simctl.isInstalled(
            environment: ["DEVELOPER_DIR": folder.path], selectedLink: missingLink))
        let link = folder.appendingPathComponent("xcode_select_link").path
        try FileManager.default.createSymbolicLink(
            atPath: link, withDestinationPath: folder.path)
        #expect(Simctl.isInstalled(environment: [:], selectedLink: link))
    }
}
