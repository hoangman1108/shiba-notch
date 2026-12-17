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

    @Test(arguments: [
        (0, 100, "0%"), (5, 0, "0%"), (1, 1000, "<1%"), (10, 1000, "1%"), (505, 1000, "51%"),
        (991, 1000, ">99%"), (997, 1000, ">99%"), (1000, 1000, "100%"),
    ])
    func formatsShare(part: Int, total: Int, expected: String) {
        #expect(TokenCount.share(part, of: total) == expected)
    }
}
