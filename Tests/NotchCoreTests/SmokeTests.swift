import Testing
import Foundation
@testable import NotchCore

@Test func configDefaultsWhenFileMissing() throws {
    let url = URL(fileURLWithPath: "/nonexistent/shiba-notch.json")
    #expect(try NotchConfig.load(from: url) == .default)
}
