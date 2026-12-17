import Testing
@testable import NotchCore

@Suite struct TokenCountTests {
    @Test(arguments: [
        (0, "0"), (-5, "0"), (950, "950"), (999, "999"), (1000, "1K"), (1050, "1.1K"),
        (9_949, "9.9K"), (9_950, "10K"), (12_345, "12K"), (999_499, "999K"), (999_700, "1M"),
        (3_400_000, "3.4M"), (735_920_376, "736M"), (3_071_295_260, "3.1B"),
    ])
    func shortensCounts(count: Int, expected: String) {
        #expect(TokenCount.short(count) == expected)
    }
}
