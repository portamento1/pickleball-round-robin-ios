import XCTest
@testable import RoundRobinCore

final class LocalPersistenceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RoundRobinCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try FileManager.default.removeItem(at: tempDir)
        }
    }

    func testSessionRoundTrip() throws {
        let store = LocalPersistence(baseURL: tempDir)
        XCTAssertNil(try store.loadSession())

        let players = [Player(name: "Ann"), Player(name: "Ben"), Player(name: "Cal"), Player(name: "Dee")]
        let schedule = try ScheduleService().generate(players: players, seed: 11)
        let state = SessionState(
            players: players,
            schedule: schedule,
            viewMode: .byPlayer,
            selectedRound: 4,
            currentRoundMarker: 3
        )

        try store.saveSession(state)
        let loaded = try XCTUnwrap(store.loadSession())
        XCTAssertEqual(loaded.players, players)
        XCTAssertEqual(loaded.viewMode, .byPlayer)
        XCTAssertEqual(loaded.selectedRound, 4)
        XCTAssertEqual(loaded.currentRoundMarker, 3)
        XCTAssertEqual(loaded.schedule?.seed, 11)
        XCTAssertEqual(loaded.schedule?.rounds, schedule.rounds)
        XCTAssertEqual(loaded.schedule?.rounds.count, 10)
        XCTAssertEqual(loaded.schedule?.players, players)
    }

    func testRostersRoundTrip() throws {
        let store = LocalPersistence(baseURL: tempDir)
        XCTAssertEqual(try store.loadRosters(), [])

        let rosters = [
            SavedRoster(name: "Tuesday Crew", playerNames: ["Ann", "Ben", "Cal", "Dee"]),
            SavedRoster(name: "Roster 12/25/26", playerNames: ["Eve", "Fay", "Gus", "Hal", "Ian"]),
        ]
        try store.saveRosters(rosters)
        let loaded = try store.loadRosters()
        XCTAssertEqual(loaded.map(\.name), rosters.map(\.name))
        XCTAssertEqual(loaded.map(\.playerNames), rosters.map(\.playerNames))
        XCTAssertEqual(loaded.map(\.id), rosters.map(\.id))
    }

    func testAtomicOverwrite() throws {
        let store = LocalPersistence(baseURL: tempDir)
        try store.saveSession(SessionState(players: [Player(name: "Ann")]))
        try store.saveSession(SessionState(players: [Player(name: "Ann"), Player(name: "Ben")]))
        let loaded = try XCTUnwrap(store.loadSession())
        XCTAssertEqual(loaded.players.map(\.name), ["Ann", "Ben"])

        let sessionFile = tempDir.appendingPathComponent(LocalPersistence.sessionFileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sessionFile.path))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
            .filter { $0.hasSuffix(".tmp") }
        XCTAssertTrue(leftovers.isEmpty)
    }
}
