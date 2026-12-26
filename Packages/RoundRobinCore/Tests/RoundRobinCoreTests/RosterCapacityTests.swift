import XCTest
@testable import RoundRobinCore

final class RosterCapacityTests: XCTestCase {
    func testSpotsLeftAndGenerateRange() {
        XCTAssertEqual(RosterCapacity.maximumPlayers, 40)
        XCTAssertEqual(RosterCapacity.minimumPlayers, 4)
        XCTAssertEqual(RosterCapacity.roundCount, 10)
        XCTAssertEqual(RosterCapacity.spotsLeft(currentCount: 0), 40)
        XCTAssertEqual(RosterCapacity.spotsLeft(currentCount: 38), 2)
        XCTAssertEqual(RosterCapacity.spotsLeft(currentCount: 40), 0)
        XCTAssertTrue(RosterCapacity.isAtCapacity(40))
        XCTAssertFalse(RosterCapacity.canGenerate(playerCount: 3))
        XCTAssertTrue(RosterCapacity.canGenerate(playerCount: 4))
        XCTAssertTrue(RosterCapacity.canGenerate(playerCount: 40))
        XCTAssertFalse(RosterCapacity.canGenerate(playerCount: 41))
    }

    func testBulkAddMessages() {
        XCTAssertEqual(RosterCapacity.bulkAddStatus(currentCount: 40, parsedCount: 1), .rosterFull)
        XCTAssertEqual(
            RosterCapacity.bulkAddMessage(currentCount: 40, parsedCount: 3),
            "Maximum 40 players reached. Remove players before adding more."
        )
        XCTAssertEqual(
            RosterCapacity.bulkAddStatus(currentCount: 38, parsedCount: 5),
            .overflow(spotsLeft: 2, extraNames: 3)
        )
        XCTAssertEqual(
            RosterCapacity.bulkAddMessage(currentCount: 38, parsedCount: 5),
            "Maximum 40 players. 2 spots left; remove 3 names to add."
        )
        XCTAssertNil(RosterCapacity.bulkAddMessage(currentCount: 38, parsedCount: 2))
        XCTAssertEqual(RosterCapacity.bulkAddStatus(currentCount: 10, parsedCount: 4), .allowed)
    }

    func testReplaceAndAddLoadMessages() {
        XCTAssertNil(RosterCapacity.replaceLoadMessage(selectedCount: 40))
        XCTAssertEqual(
            RosterCapacity.replaceLoadMessage(selectedCount: 42),
            "Maximum 40 players. Deselect 2 to continue."
        )

        let current = (1...38).map { "P\($0)" }
        XCTAssertEqual(
            RosterCapacity.addToCurrentCount(currentNames: current, selectedNames: ["P1", "Ann", "Ben", "Cal"]),
            41
        )
        XCTAssertEqual(
            RosterCapacity.addToCurrentMessage(currentNames: current, selectedNames: ["P1", "Ann", "Ben", "Cal"]),
            "Maximum 40 players. Deselect 1 to continue."
        )
        XCTAssertNil(
            RosterCapacity.addToCurrentMessage(currentNames: current, selectedNames: ["Ann", "Ben"])
        )
    }
}
