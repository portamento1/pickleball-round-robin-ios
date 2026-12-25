//
//  RoundRobinScheduler.swift
//  Social doubles pickleball round-robin scheduler.
//
//  Zero dependencies (Foundation only). Drop this file into an iOS app target.
//  Players are identified by indices 0..<playerCount and are all treated as equal.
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

/// Errors thrown for invalid input.
public enum RRSchedulerError: Error, Equatable, LocalizedError, Sendable {
    case tooFewPlayers(Int)
    case invalidCourtCount(Int)
    case invalidRoundCount(Int)

    public var errorDescription: String? {
        switch self {
        case .tooFewPlayers(let n):
            return "At least 4 players are required to schedule doubles (got \(n))."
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
///     var options = RRSchedulerOptions()
///     options.seed = 42                       // optional, for reproducibility
///     let schedule = try RoundRobinScheduler.generate(playerCount: 13, courts: 3, rounds: 9, options: options)
///     for round in schedule.rounds {
///         for m in round.matches { print("Court \(m.court): \(m.team1) vs \(m.team2)") }
///         print("Byes: \(round.byes)")
///     }
///
/// The search is CPU-bound; for large sessions call it from a background task, e.g.
///     let s = try await Task.detached { try RoundRobinScheduler.generate(playerCount: 20, courts: 4, rounds: 10) }.value
public enum RoundRobinScheduler {

    /// Generates a schedule.
    /// - Parameters:
    ///   - playerCount: number of players (>= 4).
    ///   - courts: number of available courts (>= 1). Only min(courts, playerCount / 4) are used.
    ///   - rounds: number of rounds (>= 1).
    ///   - options: weights, effort and optional seed.
    public static func generate(playerCount: Int,
                                courts: Int,
                                rounds: Int,
                                options: RRSchedulerOptions = RRSchedulerOptions()) throws -> RRSchedule {
        guard playerCount >= 4 else { throw RRSchedulerError.tooFewPlayers(playerCount) }
        guard courts >= 1 else { throw RRSchedulerError.invalidCourtCount(courts) }
        guard rounds >= 1 else { throw RRSchedulerError.invalidRoundCount(rounds) }
        let seed = options.seed ?? UInt64.random(in: UInt64.min...UInt64.max)
        var engine = Engine(n: playerCount, courts: courts, rounds: rounds, seed: seed, options: options)
        return engine.run(seed: seed)
    }

    /// Number of courts that will actually be used.
    public static func courtsUsed(playerCount: Int, courts: Int) -> Int {
        max(0, min(courts, playerCount / 4))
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
    var cachePartner: [[Int]] = []
    var cacheOpponent: [[Int]] = []
    var cacheCourt: [[Int]] = []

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

    func pairLists(_ rd: [Int]) -> (p: [Int], o: [Int], c: [Int]) {
        var pp: [Int] = [], op: [Int] = [], cp: [Int] = []
        pp.reserveCapacity(2 * k); op.reserveCapacity(4 * k); cp.reserveCapacity(6 * k)
        for c in 0..<k {
            let a = rd[4 * c], b = rd[4 * c + 1], x = rd[4 * c + 2], y = rd[4 * c + 3]
            pp.append(idx(a, b)); pp.append(idx(x, y))
            op.append(idx(a, x)); op.append(idx(a, y)); op.append(idx(b, x)); op.append(idx(b, y))
            let q = [a, b, x, y]
            for i in 0..<4 { for j in (i + 1)..<4 { cp.append(idx(q[i], q[j])) } }
        }
        return (pp, op, cp)
    }

    mutating func resetCounts(_ rounds: [[Int]]) {
        P = [Int](repeating: 0, count: n * n)
        O = [Int](repeating: 0, count: n * n)
        Q = [Int](repeating: 0, count: n * n)
        cachePartner = []; cacheOpponent = []; cacheCourt = []
        for rd in rounds {
            let l = pairLists(rd)
            cachePartner.append(l.p); cacheOpponent.append(l.o); cacheCourt.append(l.c)
            for i in l.p { P[i] += 1 }
            for i in l.o { O[i] += 1 }
            for i in l.c { Q[i] += 1 }
        }
    }

    /// Updates counts for replaced rounds; returns the quadratic cost delta.
    /// Does NOT write the new slots into the rounds array (caller does).
    mutating func apply(_ changes: [(Int, [Int])]) -> Double {
        var d = 0.0
        let wp = opt.partnerWeight, wo = opt.opponentWeight, wc = opt.courtVarietyWeight
        for (r, new) in changes {
            for i in cachePartner[r] { d -= wp * Double(P[i] - 1); P[i] -= 1 }
            for i in cacheOpponent[r] { d -= wo * Double(O[i] - 1); O[i] -= 1 }
            if wc != 0 { for i in cacheCourt[r] { d -= wc * Double(Q[i] - 1); Q[i] -= 1 } }
            let l = pairLists(new)
            for i in l.p { d += wp * Double(P[i]); P[i] += 1 }
            for i in l.o { d += wo * Double(O[i]); O[i] += 1 }
            if wc != 0 { for i in l.c { d += wc * Double(Q[i]); Q[i] += 1 } }
            cachePartner[r] = l.p; cacheOpponent[r] = l.o; cacheCourt[r] = l.c
        }
        return d
    }

    // MARK: Soft costs

    @inline(__always) func overlap(_ a: [Int], _ b: [Int]) -> Int {
        var c = 0
        for x in a {
            for y in b where y == x { c += 1; break }
        }
        return c
    }

    func adjacency(_ r: Int) -> Double {
        var s = opt.backToBackPartnerWeight * Double(overlap(cachePartner[r], cachePartner[r + 1]))
        if opt.backToBackOpponentWeight != 0 {
            s += opt.backToBackOpponentWeight * Double(overlap(cacheOpponent[r], cacheOpponent[r + 1]))
        }
        return s
    }

    func adjacencyAround(_ rs: [Int]) -> Double {
        var set = Set<Int>()
        for r in rs {
            if r > 0 { set.insert(r - 1) }
            if r + 1 < R { set.insert(r) }
        }
        return set.reduce(0.0) { $0 + adjacency($1) }
    }

    func consecutiveByeCost(_ byes: [[Int]]) -> Double {
        if avoidConsecutiveByes || B == 0 { return 0 }
        var s = 0
        for r in 1..<R { s += overlap(byes[r], byes[r - 1]) }
        return opt.consecutiveByeWeight * Double(s)
    }

    func consecutiveByeAround(_ byes: [[Int]], _ rs: [Int]) -> Double {
        if avoidConsecutiveByes || B == 0 { return 0 }
        var set = Set<Int>()
        for r in rs {
            if r > 0 { set.insert(r) }
            if r + 1 < R { set.insert(r + 1) }
        }
        var s = 0
        for i in set { s += overlap(byes[i], byes[i - 1]) }
        return opt.consecutiveByeWeight * Double(s)
    }

    func fullCost(_ rounds: [[Int]], _ byes: [[Int]]) -> Double {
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

    func createsConsecutiveBye(_ byes: [[Int]], _ changed: [Int: [Int]]) -> Bool {
        func get(_ r: Int) -> [Int] { changed[r] ?? byes[r] }
        for r in changed.keys {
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
            var newByes: [Int: [Int]] = [:]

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
                if avoidConsecutiveByes && createsConsecutiveBye(byes, [r: nb]) { continue }
                var new = rounds[r]
                new[s1] = y
                changes = [(r, new)]
                newByes = [r: nb]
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
                let nb = [r1: nb1, r2: nb2]
                if avoidConsecutiveByes && createsConsecutiveBye(byes, nb) { continue }
                var n1 = rounds[r1]
                var n2 = rounds[r2]
                guard let sy = n1.firstIndex(of: y), let sx = n2.firstIndex(of: x) else { continue }
                n1[sy] = x
                n2[sx] = y
                changes = [(r1, n1), (r2, n2)]
                newByes = nb
            }

            let rs = changes.map { $0.0 }
            var before = adjacencyAround(rs)
            let oldRounds = rs.map { ($0, rounds[$0]) }
            var oldByes: [Int: [Int]] = [:]
            if !newByes.isEmpty {
                before += consecutiveByeAround(byes, rs)
                for r in rs { oldByes[r] = byes[r] }
            }
            var d = apply(changes)
            for (r, slots) in changes { rounds[r] = slots }
            for (r, nb) in newByes { byes[r] = nb }
            var after = adjacencyAround(rs)
            if !newByes.isEmpty { after += consecutiveByeAround(byes, rs) }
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
                for (r, ob) in oldByes { byes[r] = ob }
            }
        }
        return (bestRounds, bestByes, best)
    }

    // MARK: Stats

    func computeStats(_ rounds: [[Int]], _ byes: [[Int]], cost: Double) -> RRScheduleStats {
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
                consecutive += Set(byes[r]).intersection(Set(byes[r - 1])).count
                backToBack += Set(cachePartner[r]).intersection(Set(cachePartner[r - 1])).count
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
