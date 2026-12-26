import XCTest
@testable import RoundRobinCore

final class PlayerNameParserTests: XCTestCase {
    func testNormalizeTrimsAndCollapsesSpaces() {
        XCTAssertEqual(PlayerNameParser.normalize("  Ann   Marie  "), "Ann Marie")
        XCTAssertEqual(PlayerNameParser.normalize("\nKim\t"), "Kim")
        XCTAssertEqual(PlayerNameParser.normalize("   "), "")
    }

    func testSingleAddValidation() {
        XCTAssertEqual(
            PlayerNameParser.validateSingleAdd("  Ann  ", existing: []),
            .valid("Ann")
        )
        XCTAssertEqual(
            PlayerNameParser.validateSingleAdd("   ", existing: ["Ann"]),
            .blank
        )
        XCTAssertEqual(
            PlayerNameParser.validateSingleAdd("Kim", existing: ["kim "]),
            .duplicate(existingName: "kim ")
        )
    }

    func testCaseDiacriticAndWhitespaceDuplicates() {
        XCTAssertTrue(PlayerNameParser.isDuplicate("kim ", among: ["Kim"]))
        XCTAssertTrue(PlayerNameParser.isDuplicate("KIM", among: ["kim"]))
        XCTAssertTrue(PlayerNameParser.isDuplicate("Jose", among: ["José"]))
        XCTAssertTrue(PlayerNameParser.isDuplicate("  Ann   Marie ", among: ["Ann Marie"]))
        XCTAssertFalse(PlayerNameParser.isDuplicate("Ann", among: ["Anne"]))
    }

    func testThirtyCharacterLimit() {
        let thirty = String(repeating: "A", count: 30)
        let thirtyOne = String(repeating: "B", count: 31)
        XCTAssertEqual(
            PlayerNameParser.validateSingleAdd(thirty, existing: []),
            .valid(thirty)
        )
        XCTAssertEqual(
            PlayerNameParser.validateSingleAdd(thirtyOne, existing: []),
            .tooLong(max: 30)
        )
        XCTAssertEqual(PlayerNameParser.maxNameLength, 30)
    }

    func testInlineEditAllowsSameName() {
        XCTAssertEqual(
            PlayerNameParser.validateSingleAdd("Kim", existing: ["Kim", "Ann"], excluding: "Kim"),
            .valid("Kim")
        )
        XCTAssertEqual(
            PlayerNameParser.validateSingleAdd("Ann", existing: ["Kim", "Ann"], excluding: "Kim"),
            .duplicate(existingName: "Ann")
        )
    }

    func testBulkPasteDelimiters() {
        let text = "Ann, Ben; Cal\nDee\tEve"
        let result = PlayerNameParser.parseBulk(text)
        XCTAssertEqual(result.validNames, ["Ann", "Ben", "Cal", "Dee", "Eve"])
        XCTAssertTrue(result.skippedDuplicates.isEmpty)
    }

    func testListMarkerStripping() {
        let text = """
        1. Ann
        2) Ben
        - Cal
        • Dee
        "Eve"
        'Fay'
        """
        let result = PlayerNameParser.parseBulk(text)
        XCTAssertEqual(result.validNames, ["Ann", "Ben", "Cal", "Dee", "Eve", "Fay"])
    }

    func testKeepsApostrophesHyphensAccentsAndEmoji() {
        let text = "O'Brien, Mary-Ann, José, Ace 🏓"
        let result = PlayerNameParser.parseBulk(text)
        XCTAssertEqual(result.validNames, ["O'Brien", "Mary-Ann", "José", "Ace 🏓"])
    }

    func testBlankFilteringAndDuplicateSkipping() {
        let text = "Ann, , Kim\n\nkim\nBen, Ann"
        let result = PlayerNameParser.parseBulk(text, existing: ["Dee"])
        XCTAssertEqual(result.validNames, ["Ann", "Kim", "Ben"])
        XCTAssertEqual(result.skippedDuplicates, ["kim", "Ann"])
        XCTAssertGreaterThanOrEqual(result.ignoredBlanks, 2)
    }

    func testBulkSkipsNamesAlreadyOnRoster() {
        let result = PlayerNameParser.parseBulk("Kim, Ann", existing: ["kim "])
        XCTAssertEqual(result.validNames, ["Ann"])
        XCTAssertEqual(result.skippedDuplicates, ["Kim"])
    }

    func testBulkParsedCountIsUsedForFortyPlayerCap() {
        let existing = (1...38).map { "P\($0)" }
        let result = PlayerNameParser.parseBulk("Ann, Ben, Cal, P1, , Ann", existing: existing)
        XCTAssertEqual(result.validNames, ["Ann", "Ben", "Cal"])
        XCTAssertEqual(result.skippedDuplicates, ["P1", "Ann"])
        XCTAssertEqual(
            RosterCapacity.bulkAddMessage(currentCount: existing.count, parsedCount: result.validNames.count),
            "Maximum 40 players. 2 spots left; remove 1 names to add."
        )
    }
}
