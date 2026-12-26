//
//  RoundRobinScheduler.swift
//  Social doubles pickleball round-robin scheduler.
//
//  Zero dependencies (Foundation only). Drop this file into an iOS app target.
//  Players are identified by indices 0..<playerCount and are all treated as equal.
//
//  App defaults (David Wright, 2026-12-26): 10 rounds, unlimited courts
//  (courts = floor(N / 4), byes per round = N % 4), rosters of 4...40 players.
//
//      let schedule = try RoundRobinScheduler.generate(playerCount: players.count)
//      // or, keeping the app's Player identity (App_spec.md 5.1):
//      let schedule = try RoundRobinScheduler.generate(players: players)   // players[i] <-> index i
//
//  Algorithm summary
//  -----------------
//  * Byes are a hard invariant. A rotating bye template gives every player a bye
//    count of floor or ceil of the average (spread <= 1) and, whenever the byes per
//    round B satisfy B <= N/2, guarantees nobody sits out two rounds in a row.
//    Moves that touch byes are accepted only if they preserve those invariants.
//  * Moves: intra-court re-partnering, inter-court player swaps, team swaps between
//    courts (changes opponents, keeps partners), active/bye swaps within a round,
//    and bye-round swaps across two rounds (preserves every player's bye count).
//  * Cost: convex c*(c-1)/2 on partner, opponent and same-court counts, plus small
//    penalties for back-to-back partner/opponent repeats. Evaluated incrementally.
//  * Greedy initialization + simulated annealing with geometric cooling, multi-start.
//

import Foundation

// MARK: - Public models

/// A doubles match on one court: team1 vs team2, each holding two player indices.
public struct RRMatch: Hashable, Codable, Sendable {
    /// 1-based court number.
    public var court: Int
    public var team1: [Int]
    public var team2: [Int]

    public init(court: Int, team1: [Int], team2: [Int]) {
        self.court = court
        self.team1 = team1
        self.team2 = team2
    }

    public var players: [Int] { team1 + team2 }
}

/// One round: the matches played simultaneously plus the players sitting out.
public struct RRRound: Hashable, Codable, Sendable {
    /// 1-based round number.
    public var number: Int
    public var matches: [RRMatch]
    /// Player indices sitting out this round (sorted).
    public var byes: [Int]

    public init(number: Int, matches: [RRMatch], byes: [Int]) {
        self.number = number
        self.matches = matches
        self.byes = byes
    }
}

/// Quality metrics for a generated schedule.
public struct RRScheduleStats: Hashable, Codable, Sendable {
    /// Sum over pairs of max(0, partnerCount - 1): total repeated partnerships.
    public var partnerRepeats: Int
    /// Highest number of times any two players were partners.
    public var maxPartnerCount: Int
    /// Fewest / most times any two players were opponents.
    public var minOpponentCount: Int
    public var maxOpponentCount: Int
    /// max byes - min byes over all players (0 or 1 when balanced).
    public var byeSpread: Int
    /// Number of (player, round) occurrences of sitting out two rounds in a row.
    public var consecutiveByes: Int
    /// Number of partnerships repeated in consecutive rounds.
    public var backToBackPartnerRepeats: Int
    /// Final internal objective value (lower is better).
    public var cost: Double

    public init(partnerRepeats: Int, maxPartnerCount: Int, minOpponentCount: Int,
                maxOpponentCount: Int, byeSpread: Int, consecutiveByes: Int,
                backToBackPartnerRepeats: Int, cost: Double) {
        self.partnerRepeats = partnerRepeats
        self.maxPartnerCount = maxPartnerCount
        self.minOpponentCount = minOpponentCount
        self.maxOpponentCount = maxOpponentCount
        self.byeSpread = byeSpread
        self.consecutiveByes = consecutiveByes
        self.backToBackPartnerRepeats = backToBackPartnerRepeats
        self.cost = cost
    }
}

/// A complete schedule.
public struct RRSchedule: Hashable, Codable, Sendable {
    public var playerCount: Int
    /// Courts actually used per round = min(courts requested, playerCount / 4).
    public var courtsUsed: Int
    public var rounds: [RRRound]
    public var stats: RRScheduleStats
    /// Seed actually used (useful to reproduce a schedule).
    public var seed: UInt64

    public init(playerCount: Int, courtsUsed: Int, rounds: [RRRound], stats: RRScheduleStats, seed: UInt64) {
        self.playerCount = playerCount
        self.courtsUsed = courtsUsed
        self.rounds = rounds
        self.stats = stats
        self.seed = seed
    }

    /// Rounds (1-based numbers) in which the given player sits out.
    public func byeRounds(for player: Int) -> [Int] {
        rounds.filter { $0.byes.contains(player) }.map { $0.number }
    }
}

/// Tunable weights and search effort.
public struct RRSchedulerOptions: Hashable, Codable, Sendable {
    /// Weight of partner-repeat cost c*(c-1)/2.
    public var partnerWeight: Double = 100
    /// Weight of opponent-repeat cost c*(c-1)/2.
    public var opponentWeight: Double = 12
    /// Soft penalty when the same two players partner in consecutive rounds.
    public var backToBackPartnerWeight: Double = 6
    /// Soft penalty when the same two players are opponents in consecutive rounds.
    public var backToBackOpponentWeight: Double = 1.5
    /// Small tie-breaker discouraging the same players sharing a court repeatedly.
    public var courtVarietyWeight: Double = 0.5
    /// Penalty per consecutive bye, applied only when consecutive byes are unavoidable (B > N/2).
    public var consecutiveByeWeight: Double = 60
    /// Annealing iterations per restart.
    public var iterationsPerRestart: Int = 10_000
    /// Number of independent restarts; the best schedule is returned.
    public var restarts: Int = 6
    /// Fixed seed for reproducible schedules (unit tests). nil = random seed.
    public var seed: UInt64? = nil

    public init() {}

    /// Faster settings for very large sessions or background regeneration.
    public static var fast: RRSchedulerOptions {
        var o = RRSchedulerOptions()
        o.iterationsPerRestart = 4_000
        o.restarts = 3
        return o
    }

    /// Higher-quality settings (roughly 3x the default effort).
    public static var thorough: RRSchedulerOptions {
        var o = RRSchedulerOptions()
        o.iterationsPerRestart = 20_000
        o.restarts = 10
        return o
    }
}

/// A player as the app knows them (`App_spec.md` 5.1: identity is the `id`, never the name).
/// The scheduler only uses the position in the input array; `id` and `name` are carried
/// through so results can be mapped back without the scheduler interpreting names.
public struct RRPlayer: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

/// Errors thrown for invalid input.
public enum RRSchedulerError: Error, Equatable, LocalizedError, Sendable {
    case tooFewPlayers(Int)
    case tooManyPlayers(Int)
    case invalidCourtCount(Int)
    case invalidRoundCount(Int)
    /// A name-based input contained an empty or whitespace-only name at this index.
    case blankPlayerName(Int)
    /// A `[RRPlayer]` input contained the same `id` twice.
    case duplicatePlayerID(UUID)
    /// A resolved schedule was asked to map an index outside the supplied player list.
    case playerIndexOutOfRange(Int)

    public var errorDescription: String? {
        switch self {
        case .tooFewPlayers(let n):
            return "At least \(RoundRobinScheduler.minPlayers) players are required to schedule doubles (got \(n))."
        case .tooManyPlayers(let n):
            return "At most \(RoundRobinScheduler.maxPlayers) players are supported (got \(n))."
        case .blankPlayerName(let i):
            return "Player \(i + 1) has a blank name."
        case .duplicatePlayerID(let id):
            return "Two players share the same id (\(id.uuidString))."
        case .playerIndexOutOfRange(let i):
            return "Player index \(i) is outside the supplied player list."
        case .invalidCourtCount(let c):
            return "At least 1 court is required (got \(c))."
        case .invalidRoundCount(let r):
            return "At least 1 round is required (got \(r))."
        }
    }
}

// MARK: - Scheduler

/// Generates social doubles round-robin schedules.
///
/// Standard app call: 10 rounds, unlimited courts (`floor(N / 4)` courts, `N % 4` byes).
///
///     var options = RRSchedulerOptions()
///     options.seed = 42                       // optional, for reproducibility
///     let schedule = try RoundRobinScheduler.generate(playerCount: 13, options: options)
///     for round in schedule.rounds {
///         for m in round.matches { print("Court \(m.court): \(m.team1) vs \(m.team2)") }
///         print("Byes: \(round.byes)")
///     }
///
/// Players are indices `0..<playerCount` in the order the app supplied them.
/// The search is CPU-bound; call it off the main thread, e.g.
///     let s = try await Task.detached { try RoundRobinScheduler.generate(playerCount: 40) }.value
///
/// Determinism: the same player count, courts, rounds, options and seed always produce
/// the same schedule (SplitMix64). `options.seed == nil` draws a fresh random seed, which
/// is recorded in `schedule.seed`; Regenerate should pass a new seed or leave it nil.
public enum RoundRobinScheduler {

    /// Smallest supported roster.
    public static let minPlayers = 4
    /// Largest supported roster.
    public static let maxPlayers = 40
    /// Standard number of rounds.
    public static let defaultRounds = 10
    /// Version of this scheduler, for schedule metadata and bug reports.
    public static let version = "2.0.0"

    /// Courts used per round with unlimited courts: `floor(playerCount / 4)`.
    public static func unlimitedCourts(playerCount: Int) -> Int {
        max(0, playerCount / 4)
    }

    /// Byes per round with unlimited courts: `playerCount % 4`.
    public static func byesPerRound(playerCount: Int) -> Int {
        playerCount < 0 ? 0 : playerCount % 4
    }

    /// Standard entry point: `defaultRounds` (10) rounds on unlimited courts.
    /// - Throws: `RRSchedulerError.tooFewPlayers` if `playerCount < 4`,
    ///   `RRSchedulerError.tooManyPlayers` if `playerCount > 40`.
    public static func generate(playerCount: Int,
                                rounds: Int = RoundRobinScheduler.defaultRounds,
                                options: RRSchedulerOptions = RRSchedulerOptions()) throws -> RRSchedule {
        try validatePlayerCount(playerCount)
        return try generate(playerCount: playerCount,
                            courts: max(1, playerCount / 4),
                            rounds: rounds,
                            options: options)
    }

    /// Generates a schedule with an explicit court count.
    /// Only `min(courts, playerCount / 4)` courts are used, so any `courts >= floor(N / 4)`
    /// gives unlimited-court behavior. A smaller value caps the courts (limited-court mode,
    /// not used by v1) and increases the byes per round.
    /// - Parameters:
    ///   - playerCount: number of players (4...40).
    ///   - courts: number of available courts (>= 1).
    ///   - rounds: number of rounds (>= 1).
    ///   - options: weights, effort and optional seed.
    public static func generate(playerCount: Int,
                                courts: Int,
                                rounds: Int,
                                options: RRSchedulerOptions = RRSchedulerOptions()) throws -> RRSchedule {
        try validatePlayerCount(playerCount)
        guard courts >= 1 else { throw RRSchedulerError.invalidCourtCount(courts) }
        guard rounds >= 1 else { throw RRSchedulerError.invalidRoundCount(rounds) }
        let seed = options.seed ?? UInt64.random(in: UInt64.min...UInt64.max)
        var engine = Engine(n: playerCount, courts: courts, rounds: rounds, seed: seed, options: options)
        return engine.run(seed: seed)
    }

    /// Convenience for the app's player model. Player `players[i]` is index `i` in the result.
    /// Unlimited courts. Names are not interpreted, so duplicate display names are harmless
    /// here (the app rejects them earlier, per `App_spec.md` 5.2).
    public static func generate(players: [RRPlayer],
                                rounds: Int = RoundRobinScheduler.defaultRounds,
                                options: RRSchedulerOptions = RRSchedulerOptions()) throws -> RRSchedule {
        var seen = Set<UUID>()
        for p in players where !seen.insert(p.id).inserted {
            throw RRSchedulerError.duplicatePlayerID(p.id)
        }
        return try generate(playerCount: players.count, rounds: rounds, options: options)
    }

    /// Convenience for a plain list of names (index = position in `playerNames`).
    /// Unlimited courts. Blank or whitespace-only names are rejected; the app normally
    /// filters them before calling.
    public static func generate(playerNames: [String],
                                rounds: Int = RoundRobinScheduler.defaultRounds,
                                options: RRSchedulerOptions = RRSchedulerOptions()) throws -> RRSchedule {
        for (i, name) in playerNames.enumerated()
        where name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw RRSchedulerError.blankPlayerName(i)
        }
        return try generate(playerCount: playerNames.count, rounds: rounds, options: options)
    }

    /// Number of courts that will actually be used.
    public static func courtsUsed(playerCount: Int, courts: Int) -> Int {
        max(0, min(courts, playerCount / 4))
    }

    static func validatePlayerCount(_ playerCount: Int) throws {
        guard playerCount >= minPlayers else { throw RRSchedulerError.tooFewPlayers(playerCount) }
        guard playerCount <= maxPlayers else { throw RRSchedulerError.tooManyPlayers(playerCount) }
    }
}

// MARK: - Resolved (player-based) view

/// A match with the app's players substituted for indices.
public struct RRResolvedMatch: Hashable, Codable, Sendable {
    public var court: Int
    public var team1: [RRPlayer]
    public var team2: [RRPlayer]
}

public struct RRResolvedRound: Hashable, Codable, Sendable {
    public var number: Int
    public var matches: [RRResolvedMatch]
    public var byes: [RRPlayer]
}

/// A schedule expressed in `RRPlayer`s, for views that do not want to map indices.
public struct RRResolvedSchedule: Hashable, Codable, Sendable {
    public var players: [RRPlayer]
    public var courtsUsed: Int
    public var rounds: [RRResolvedRound]
    public var stats: RRScheduleStats
    public var seed: UInt64
}

extension RRSchedule {
    /// Maps every index back to `players[index]`, where `players` is the array passed to
    /// `generate(players:)` (same order).
    public func resolved(with players: [RRPlayer]) throws -> RRResolvedSchedule {
        func player(_ i: Int) throws -> RRPlayer {
            guard i >= 0 && i < players.count else { throw RRSchedulerError.playerIndexOutOfRange(i) }
            return players[i]
        }
        guard players.count == playerCount else {
            throw RRSchedulerError.playerIndexOutOfRange(players.count)
        }
        let resolvedRounds = try rounds.map { rd in
            RRResolvedRound(number: rd.number,
                            matches: try rd.matches.map { m in
                                RRResolvedMatch(court: m.court,
                                                team1: try m.team1.map(player),
                                                team2: try m.team2.map(player))
                            },
                            byes: try rd.byes.map(player))
        }
        return RRResolvedSchedule(players: players, courtsUsed: courtsUsed,
                                  rounds: resolvedRounds, stats: stats, seed: seed)
    }
}

// MARK: - Deterministic PRNG (SplitMix64)

struct SplitMix64: Sendable {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in [0, 1).
    mutating func double() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }

    /// Uniform in 0..<n (n >= 1).
    mutating func int(_ n: Int) -> Int {
        Int(double() * Double(n))
    }

    mutating func shuffle(_ a: inout [Int]) {
        guard a.count > 1 else { return }
        for i in stride(from: a.count - 1, to: 0, by: -1) {
            let j = int(i + 1)
            a.swapAt(i, j)
        }
    }

    /// Two distinct values in 0..<n (n >= 2).
    mutating func twoDistinct(_ n: Int) -> (Int, Int) {
        let i = int(n)
        var j = int(n - 1)
        if j >= i { j += 1 }
        return (i, j)
    }
}

// MARK: - Engine

private struct Engine {
    let n: Int
    let R: Int
    let k: Int          // courts used
    let B: Int          // byes per round
    let opt: RRSchedulerOptions
    let avoidConsecutiveByes: Bool
    var rng: SplitMix64

    // Pair-count matrices, flattened n*n (symmetric).
    var P: [Int] = []   // partner counts
    var O: [Int] = []   // opponent counts
    var Q: [Int] = []   // same-court counts

    // Cached pair lists per round (flattened indices).
    // Flat per-round pair caches (round r occupies [r*stride, (r+1)*stride)).
    // Flat storage avoids the reference-counting traffic of nested arrays.
    var cachePartner: [Int] = []   // stride 2k
    var cacheOpponent: [Int] = []  // stride 4k
    var cacheCourt: [Int] = []     // stride 6k
    var scratchP: [Int] = []
    var scratchO: [Int] = []
    var scratchQ: [Int] = []

    init(n: Int, courts: Int, rounds: Int, seed: UInt64, options: RRSchedulerOptions) {
        self.n = n
        self.R = rounds
        self.k = min(courts, n / 4)
        self.B = n - 4 * self.k
        self.opt = options
        self.avoidConsecutiveByes = 2 * self.B <= n
        self.rng = SplitMix64(seed: seed)
    }

    @inline(__always) func idx(_ a: Int, _ b: Int) -> Int { a < b ? a * n + b : b * n + a }

    // MARK: Run

    mutating func run(seed: UInt64) -> RRSchedule {
        var bestRounds: [[Int]]
        var bestByes: [[Int]]
        var bestCost: Double

        if n == 4 && k == 1 {
            // Exactly four players: cycle through the 3 distinct partner pairings.
            let base = [[0, 1, 2, 3], [0, 2, 1, 3], [0, 3, 1, 2]]
            var lab = [0, 1, 2, 3]
            rng.shuffle(&lab)
            bestRounds = (0..<R).map { r in base[r % 3].map { lab[$0] } }
            bestByes = Array(repeating: [], count: R)
            resetCounts(bestRounds)
            bestCost = fullCost(bestRounds, bestByes)
        } else {
            bestRounds = []
            bestByes = []
            bestCost = Double.infinity
            let restarts = max(1, opt.restarts)
            for _ in 0..<restarts {
                let (rounds0, byes0) = build()
                let (rounds, byes, cost) = anneal(rounds0, byes0)
                if cost < bestCost - 1e-9 {
                    bestCost = cost
                    bestRounds = rounds
                    bestByes = byes
                }
            }
        }

        let rr: [RRRound] = (0..<R).map { r in
            let matches = (0..<k).map { c -> RRMatch in
                let s = 4 * c
                let rd = bestRounds[r]
                return RRMatch(court: c + 1, team1: [rd[s], rd[s + 1]], team2: [rd[s + 2], rd[s + 3]])
            }
            return RRRound(number: r + 1, matches: matches, byes: bestByes[r].sorted())
        }
        resetCounts(bestRounds)   // stats must reflect the best schedule, not the last restart
        bestCost = fullCost(bestRounds, bestByes)
        let stats = computeStats(bestRounds, bestByes, cost: bestCost)
        return RRSchedule(playerCount: n, courtsUsed: k, rounds: rr, stats: stats, seed: seed)
    }

    // MARK: Byes

    mutating func byeTemplate() -> [[Int]] {
        if B == 0 { return Array(repeating: [], count: R) }
        var labels = Array(0..<n)
        rng.shuffle(&labels)
        var out: [[Int]] = []
        if avoidConsecutiveByes {
            // Window of B byes advancing by B each round: consecutive windows never overlap.
            for r in 0..<R {
                out.append((0..<B).map { labels[(r * B + $0) % n] }.sorted())
            }
        } else {
            // Rotate the window of players who play; bye counts remain balanced.
            let play = n - B
            for r in 0..<R {
                var playing = Set<Int>()
                for j in 0..<play { playing.insert((r * play + j) % n) }
                out.append((0..<n).filter { !playing.contains($0) }.map { labels[$0] }.sorted())
            }
        }
        return out
    }

    // MARK: Initialization

    mutating func build() -> ([[Int]], [[Int]]) {
        let template = byeTemplate()
        var pc = [Int](repeating: 0, count: n * n)
        var oc = [Int](repeating: 0, count: n * n)
        var rounds: [[Int]] = []
        var byes: [[Int]] = []
        for r in 0..<R {
            let bs = Set(template[r])
            let active = (0..<n).filter { !bs.contains($0) }
            let rd = greedyRound(active, pc, oc)
            for c in 0..<k {
                let a = rd[4 * c], b = rd[4 * c + 1], x = rd[4 * c + 2], y = rd[4 * c + 3]
                pc[idx(a, b)] += 1
                pc[idx(x, y)] += 1
                for p in [a, b] { for q in [x, y] { oc[idx(p, q)] += 1 } }
            }
            rounds.append(rd)
            byes.append(template[r].sorted())
        }
        return (rounds, byes)
    }

    mutating func greedyRound(_ active: [Int], _ pc: [Int], _ oc: [Int]) -> [Int] {
        var pool = active
        rng.shuffle(&pool)
        var slots: [Int] = []
        for _ in 0..<k {
            var grp = [pool.removeLast()]
            while grp.count < 4 {
                var bestP = pool[0]
                var bestS = Double.infinity
                for p in pool {
                    var s = 0.0
                    for q in grp { s += Double(3 * pc[idx(p, q)] + oc[idx(p, q)]) }
                    s += rng.double() * 0.1
                    if s < bestS { bestS = s; bestP = p }
                }
                grp.append(bestP)
                pool.removeAll { $0 == bestP }
            }
            let a = grp[0], b = grp[1], c = grp[2], d = grp[3]
            let options = [[a, b, c, d], [a, c, b, d], [a, d, b, c]]
            var bestOpt = options[0]
            var bestScore = Double.infinity
            for o in options {
                let s = Double(3 * (pc[idx(o[0], o[1])] + pc[idx(o[2], o[3])])
                               + oc[idx(o[0], o[2])] + oc[idx(o[0], o[3])]
                               + oc[idx(o[1], o[2])] + oc[idx(o[1], o[3])]) + rng.double() * 0.1
                if s < bestScore { bestScore = s; bestOpt = o }
            }
            slots.append(contentsOf: bestOpt)
        }
        return slots
    }

    // MARK: Pair lists & counts

    /// Writes the partner / opponent / same-court pair indices of one round into the scratch buffers.
    mutating func fillScratch(_ rd: [Int]) {
        var ip = 0, io = 0, iq = 0
        for c in 0..<k {
            let a = rd[4 * c], b = rd[4 * c + 1], x = rd[4 * c + 2], y = rd[4 * c + 3]
            scratchP[ip] = idx(a, b); scratchP[ip + 1] = idx(x, y); ip += 2
            scratchO[io] = idx(a, x); scratchO[io + 1] = idx(a, y)
            scratchO[io + 2] = idx(b, x); scratchO[io + 3] = idx(b, y); io += 4
            scratchQ[iq] = idx(a, b); scratchQ[iq + 1] = idx(a, x); scratchQ[iq + 2] = idx(a, y)
            scratchQ[iq + 3] = idx(b, x); scratchQ[iq + 4] = idx(b, y); scratchQ[iq + 5] = idx(x, y); iq += 6
        }
    }

    mutating func resetCounts(_ rounds: [[Int]]) {
        P = [Int](repeating: 0, count: n * n)
        O = [Int](repeating: 0, count: n * n)
        Q = [Int](repeating: 0, count: n * n)
        cachePartner = [Int](repeating: 0, count: R * 2 * k)
        cacheOpponent = [Int](repeating: 0, count: R * 4 * k)
        cacheCourt = [Int](repeating: 0, count: R * 6 * k)
        scratchP = [Int](repeating: 0, count: 2 * k)
        scratchO = [Int](repeating: 0, count: 4 * k)
        scratchQ = [Int](repeating: 0, count: 6 * k)
        for r in rounds.indices {
            fillScratch(rounds[r])
            for i in 0..<(2 * k) { let v = scratchP[i]; cachePartner[r * 2 * k + i] = v; P[v] += 1 }
            for i in 0..<(4 * k) { let v = scratchO[i]; cacheOpponent[r * 4 * k + i] = v; O[v] += 1 }
            for i in 0..<(6 * k) { let v = scratchQ[i]; cacheCourt[r * 6 * k + i] = v; Q[v] += 1 }
        }
    }

    /// Updates counts for replaced rounds; returns the quadratic cost delta.
    /// Does NOT write the new slots into the rounds array (caller does).
    mutating func apply(_ changes: [(Int, [Int])]) -> Double {
        var d = 0.0
        let wp = opt.partnerWeight, wo = opt.opponentWeight, wc = opt.courtVarietyWeight
        for (r, new) in changes {
            let bp = r * 2 * k, bo = r * 4 * k, bq = r * 6 * k
            for i in 0..<(2 * k) { let v = cachePartner[bp + i]; d -= wp * Double(P[v] - 1); P[v] -= 1 }
            for i in 0..<(4 * k) { let v = cacheOpponent[bo + i]; d -= wo * Double(O[v] - 1); O[v] -= 1 }
            if wc != 0 { for i in 0..<(6 * k) { let v = cacheCourt[bq + i]; d -= wc * Double(Q[v] - 1); Q[v] -= 1 } }
            fillScratch(new)
            for i in 0..<(2 * k) { let v = scratchP[i]; d += wp * Double(P[v]); P[v] += 1; cachePartner[bp + i] = v }
            for i in 0..<(4 * k) { let v = scratchO[i]; d += wo * Double(O[v]); O[v] += 1; cacheOpponent[bo + i] = v }
            if wc != 0 {
                for i in 0..<(6 * k) { let v = scratchQ[i]; d += wc * Double(Q[v]); Q[v] += 1; cacheCourt[bq + i] = v }
            } else {
                for i in 0..<(6 * k) { cacheCourt[bq + i] = scratchQ[i] }
            }
        }
        return d
    }

    // MARK: Soft costs

    /// Scratch marks for `overlap` (pair indices are < n*n, player indices < n).
    var mark: [Int] = []
    var markGen = 0

    /// Number of common elements. `a` and `b` each contain distinct values
    /// (pair lists and bye lists never repeat an element), so this equals set overlap.
    mutating func overlap(_ a: [Int], _ b: [Int]) -> Int {
        if mark.isEmpty { mark = [Int](repeating: 0, count: max(1, n * n)) }
        markGen += 1
        let g = markGen
        for x in a { mark[x] = g }
        var c = 0
        for y in b where mark[y] == g { c += 1 }
        return c
    }

    /// Overlap of two slices of one flat cache: elements [a0, a0+len) and [b0, b0+len).
    mutating func overlapFlat(_ cache: [Int], _ a0: Int, _ b0: Int, _ len: Int) -> Int {
        if mark.isEmpty { mark = [Int](repeating: 0, count: max(1, n * n)) }
        markGen += 1
        let g = markGen
        for i in 0..<len { mark[cache[a0 + i]] = g }
        var c = 0
        for i in 0..<len where mark[cache[b0 + i]] == g { c += 1 }
        return c
    }

    mutating func adjacency(_ r: Int) -> Double {
        var s = opt.backToBackPartnerWeight * Double(overlapFlat(cachePartner, r * 2 * k, (r + 1) * 2 * k, 2 * k))
        if opt.backToBackOpponentWeight != 0 {
            s += opt.backToBackOpponentWeight * Double(overlapFlat(cacheOpponent, r * 4 * k, (r + 1) * 4 * k, 4 * k))
        }
        return s
    }

    /// Sum of adjacency costs on boundaries touching any round in `rs` (1 or 2 rounds).
    /// Each boundary b is the pair of rounds (b, b+1). Uses no heap allocation.
    mutating func adjacencyAround(_ rs: [Int]) -> Double {
        var b0 = -1, b1 = -1, b2 = -1
        var s = 0.0
        for r in rs {
            if r > 0 {
                let b = r - 1
                if b != b0 && b != b1 && b != b2 {
                    if b0 < 0 { b0 = b } else if b1 < 0 { b1 = b } else { b2 = b }
                    s += adjacency(b)
                }
            }
            if r + 1 < R {
                let b = r
                if b != b0 && b != b1 && b != b2 {
                    if b0 < 0 { b0 = b } else if b1 < 0 { b1 = b } else { b2 = b }
                    s += adjacency(b)
                }
            }
        }
        return s
    }

    mutating func consecutiveByeCost(_ byes: [[Int]]) -> Double {
        if avoidConsecutiveByes || B == 0 { return 0 }
        var s = 0
        for r in 1..<R { s += overlap(byes[r], byes[r - 1]) }
        return opt.consecutiveByeWeight * Double(s)
    }

    mutating func consecutiveByeAround(_ byes: [[Int]], _ rs: [Int]) -> Double {
        if avoidConsecutiveByes || B == 0 { return 0 }
        var b0 = -1, b1 = -1, b2 = -1
        var s = 0
        for r in rs {
            if r > 0 {
                let i = r
                if i != b0 && i != b1 && i != b2 {
                    if b0 < 0 { b0 = i } else if b1 < 0 { b1 = i } else { b2 = i }
                    s += overlap(byes[i], byes[i - 1])
                }
            }
            if r + 1 < R {
                let i = r + 1
                if i != b0 && i != b1 && i != b2 {
                    if b0 < 0 { b0 = i } else if b1 < 0 { b1 = i } else { b2 = i }
                    s += overlap(byes[i], byes[i - 1])
                }
            }
        }
        return opt.consecutiveByeWeight * Double(s)
    }

    mutating func fullCost(_ rounds: [[Int]], _ byes: [[Int]]) -> Double {
        var s = 0.0
        for i in 0..<n {
            for j in (i + 1)..<n {
                let m = i * n + j
                s += opt.partnerWeight * Double(P[m] * (P[m] - 1) / 2)
                s += opt.opponentWeight * Double(O[m] * (O[m] - 1) / 2)
                s += opt.courtVarietyWeight * Double(Q[m] * (Q[m] - 1) / 2)
            }
        }
        if R > 1 { for r in 0..<(R - 1) { s += adjacency(r) } }
        s += consecutiveByeCost(byes)
        return s
    }

    /// True if the proposed bye lists (which replace `byes[r]` for each changed round)
    /// would put any player on bye in two consecutive rounds.
    mutating func createsConsecutiveBye(_ byes: [[Int]], _ changedRounds: [Int], _ changedLists: [[Int]]) -> Bool {
        func get(_ r: Int) -> [Int] {
            for i in changedRounds.indices where changedRounds[i] == r { return changedLists[i] }
            return byes[r]
        }
        for r in changedRounds {
            if r > 0 && overlap(get(r), get(r - 1)) > 0 { return true }
            if r + 1 < R && overlap(get(r), get(r + 1)) > 0 { return true }
        }
        return false
    }

    // MARK: Annealing

    mutating func anneal(_ startRounds: [[Int]], _ startByes: [[Int]]) -> ([[Int]], [[Int]], Double) {
        var rounds = startRounds
        var byes = startByes
        resetCounts(rounds)
        var cur = fullCost(rounds, byes)
        var best = cur
        var bestRounds = rounds
        var bestByes = byes

        let iterations = max(1, opt.iterationsPerRestart)
        let t0 = 30.0, t1 = 0.01
        let ratio = pow(t1 / t0, 1.0 / Double(iterations))
        var temperature = t0

        for _ in 0..<iterations {
            temperature *= ratio
            let mv = rng.double()
            // 0 intra-court, 1 inter-court player swap, 2 bye swap, 3 bye-round swap, 4 team swap
            var mtype: Int
            if B > 0 && R > 1 && mv < 0.30 {
                mtype = 3
            } else if B > 0 && mv < 0.40 {
                mtype = 2
            } else if mv < 0.58 || k < 2 {
                mtype = 0
            } else if mv < 0.80 {
                mtype = 1
            } else {
                mtype = 4
            }
            if mtype == 2 && B == 0 { mtype = 0 }

            var changes: [(Int, [Int])] = []
            var byeRoundsChanged: [Int] = []
            var byeListsChanged: [[Int]] = []

            switch mtype {
            case 0:
                let r = rng.int(R)
                let c = rng.int(k)
                var new = rounds[r]
                let s = 4 * c
                let q0 = new[s], q1 = new[s + 1], q2 = new[s + 2], q3 = new[s + 3]
                if rng.double() < 0.5 {
                    new[s] = q0; new[s + 1] = q2; new[s + 2] = q1; new[s + 3] = q3
                } else {
                    new[s] = q0; new[s + 1] = q3; new[s + 2] = q2; new[s + 3] = q1
                }
                changes = [(r, new)]
            case 1:
                let r = rng.int(R)
                let (c1, c2) = rng.twoDistinct(k)
                let s1 = 4 * c1 + rng.int(4)
                let s2 = 4 * c2 + rng.int(4)
                var new = rounds[r]
                new.swapAt(s1, s2)
                changes = [(r, new)]
            case 4:
                let r = rng.int(R)
                let (c1, c2) = rng.twoDistinct(k)
                let a1 = 4 * c1 + 2 * rng.int(2)
                let a2 = 4 * c2 + 2 * rng.int(2)
                var new = rounds[r]
                new.swapAt(a1, a2)
                new.swapAt(a1 + 1, a2 + 1)
                changes = [(r, new)]
            case 2:
                let r = rng.int(R)
                let s1 = rng.int(4 * k)
                let bi = rng.int(B)
                let x = rounds[r][s1]      // active -> bye
                let y = byes[r][bi]        // bye -> active
                var cx = 0, cy = 0
                for bb in byes {
                    if bb.contains(x) { cx += 1 }
                    if bb.contains(y) { cy += 1 }
                }
                if cx >= cy { continue }   // would make bye spread > 1
                var nb = byes[r]
                nb[bi] = x
                if avoidConsecutiveByes && createsConsecutiveBye(byes, [r], [nb]) { continue }
                var new = rounds[r]
                new[s1] = y
                changes = [(r, new)]
                byeRoundsChanged = [r]
                byeListsChanged = [nb]
            default:
                let (r1, r2) = rng.twoDistinct(R)
                let c1 = byes[r1].filter { !byes[r2].contains($0) }
                if c1.isEmpty { continue }
                let x = c1[rng.int(c1.count)]   // sits r1, plays r2
                let c2 = byes[r2].filter { !byes[r1].contains($0) }
                if c2.isEmpty { continue }
                let y = c2[rng.int(c2.count)]   // plays r1, sits r2
                let nb1 = byes[r1].map { $0 == x ? y : $0 }
                let nb2 = byes[r2].map { $0 == y ? x : $0 }
                if avoidConsecutiveByes && createsConsecutiveBye(byes, [r1, r2], [nb1, nb2]) { continue }
                var n1 = rounds[r1]
                var n2 = rounds[r2]
                guard let sy = n1.firstIndex(of: y), let sx = n2.firstIndex(of: x) else { continue }
                n1[sy] = x
                n2[sx] = y
                changes = [(r1, n1), (r2, n2)]
                byeRoundsChanged = [r1, r2]
                byeListsChanged = [nb1, nb2]
            }

            let rs = changes.map { $0.0 }
            var before = adjacencyAround(rs)
            let oldRounds = rs.map { ($0, rounds[$0]) }
            var oldByes: [[Int]] = []
            if !byeRoundsChanged.isEmpty {
                before += consecutiveByeAround(byes, rs)
                for r in byeRoundsChanged { oldByes.append(byes[r]) }
            }
            var d = apply(changes)
            for (r, slots) in changes { rounds[r] = slots }
            for i in byeRoundsChanged.indices { byes[byeRoundsChanged[i]] = byeListsChanged[i] }
            var after = adjacencyAround(rs)
            if !byeRoundsChanged.isEmpty { after += consecutiveByeAround(byes, rs) }
            d += after - before

            if d <= 0 || rng.double() < exp(-d / temperature) {
                cur += d
                if cur < best - 1e-9 {
                    best = cur
                    bestRounds = rounds
                    bestByes = byes
                }
            } else {
                _ = apply(oldRounds)
                for (r, slots) in oldRounds { rounds[r] = slots }
                for i in byeRoundsChanged.indices { byes[byeRoundsChanged[i]] = oldByes[i] }
            }
        }
        return (bestRounds, bestByes, best)
    }

    // MARK: Stats

    mutating func computeStats(_ rounds: [[Int]], _ byes: [[Int]], cost: Double) -> RRScheduleStats {
        var partnerRepeats = 0, maxPartner = 0
        var minOpp = Int.max, maxOpp = 0
        for i in 0..<n {
            for j in (i + 1)..<n {
                let m = i * n + j
                partnerRepeats += max(0, P[m] - 1)
                maxPartner = max(maxPartner, P[m])
                minOpp = min(minOpp, O[m])
                maxOpp = max(maxOpp, O[m])
            }
        }
        var byeCount = [Int](repeating: 0, count: n)
        var consecutive = 0
        var backToBack = 0
        for r in 0..<R {
            for p in byes[r] { byeCount[p] += 1 }
            if r > 0 {
                consecutive += overlap(byes[r], byes[r - 1])
                backToBack += overlapFlat(cachePartner, r * 2 * k, (r - 1) * 2 * k, 2 * k)
            }
        }
        return RRScheduleStats(partnerRepeats: partnerRepeats,
                               maxPartnerCount: maxPartner,
                               minOpponentCount: minOpp == Int.max ? 0 : minOpp,
                               maxOpponentCount: maxOpp,
                               byeSpread: (byeCount.max() ?? 0) - (byeCount.min() ?? 0),
                               consecutiveByes: consecutive,
                               backToBackPartnerRepeats: backToBack,
                               cost: cost)
    }
}
