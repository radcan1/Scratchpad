import XCTest
@testable import PokerKit

struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {  // SplitMix64
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// "As Kd" to cards.
func cards(_ text: String) -> [Card] {
    text.split(separator: " ").map { token in
        let rank = Rank.allCases.first { ($0 == .ten ? "T" : $0.symbol) == String(token.first!) }!
        let suit: Suit = ["c": .clubs, "d": .diamonds, "h": .hearts, "s": .spades][token.last!]!
        return Card(rank, suit)
    }
}

/// A deck that deals `text` in order: seat 0's two cards, seat 1's, and so on, then the board.
func stacked(_ text: String) -> [Card] {
    let first = cards(text)
    return Card.fullDeck.filter { !first.contains($0) } + first.reversed()
}

func value(_ text: String) -> HandValue { HandValue(best: cards(text)) }

final class HandValueTests: XCTestCase {
    /// The number of five-card hands in each category is a known mathematical fact.
    func testEveryFiveCardHand() {
        let deck = Card.fullDeck
        let lock = NSLock()
        var total = [Int](repeating: 0, count: 9)
        DispatchQueue.concurrentPerform(iterations: 48) { a in
            var counts = [Int](repeating: 0, count: 9)
            for b in (a + 1)..<49 { for c in (b + 1)..<50 { for d in (c + 1)..<51 { for e in (d + 1)..<52 {
                counts[HandValue(best: [deck[a], deck[b], deck[c], deck[d], deck[e]]).category.rawValue] += 1
            } } } }
            lock.lock()
            for i in 0..<9 { total[i] += counts[i] }
            lock.unlock()
        }
        XCTAssertEqual(total, [1_302_540, 1_098_240, 123_552, 54_912, 10_200, 5_108, 3_744, 624, 40])
    }

    /// Seven-card evaluation must equal the best of all 21 five-card hands.
    func testSevenCardsMatchBestFive() {
        var rng = SeededRNG(state: 1)
        for _ in 0..<3000 {
            let seven = Array(Card.fullDeck.shuffled(using: &rng).prefix(7))
            var best = 0
            for i in 0..<6 { for j in (i + 1)..<7 {
                let five = seven.indices.filter { $0 != i && $0 != j }.map { seven[$0] }
                best = max(best, HandValue(best: five).score)
            } }
            XCTAssertEqual(HandValue(best: seven).score, best, "\(seven.map(\.spoken))")
        }
    }

    func testOrdering() {
        XCTAssertLessThan(value("As 2d 3c 4h 5s"), value("2d 3c 4h 5s 6s"))
        XCTAssertGreaterThan(value("As Ad Kc 4h 5s"), value("Ah Ac Qc 4d 5d"))
        XCTAssertEqual(value("As Kd Qc Jh Ts 2c 3c"), value("Ad Kc Qh Js Td 2d 3h"))
    }

    func testSpoken() {
        XCTAssertEqual(value("6s 6d").spoken, "pair of sixes")
        XCTAssertEqual(value("Ks Kd 7c 7h 2s").spoken, "two pair, kings and sevens")
        XCTAssertEqual(value("As Ks Qs Js Ts").spoken, "royal flush")
        XCTAssertEqual(value("As 2d 3c 4h 5s").spoken, "straight, five high")
        XCTAssertEqual(value("9s 9d 9c 4h 4s").spoken, "full house, nines full of fours")
    }
}

final class HoldemGameTests: XCTestCase {
    func testBigBlindGetsOption() {
        var g = HoldemGame(stacks: [1000, 1000, 1000], button: 2)
        g.startHand(deck: stacked(""))
        XCTAssertEqual(g.button, 0)
        XCTAssertEqual(g.toAct, 0)
        g.apply(.call)
        g.apply(.call)
        XCTAssertEqual(g.toAct, 2)
        XCTAssertEqual(g.legalActions?.canCheck, true)
        g.apply(.check)
        XCTAssertEqual(g.street, .flop)
        XCTAssertEqual(g.toAct, 1)
    }

    func testHeadsUpDealerIsSmallBlindAndActsFirst() {
        var g = HoldemGame(stacks: [1000, 1000], button: 1)
        g.startHand(deck: stacked(""))
        XCTAssertEqual(g.players[0].bet, 10)
        XCTAssertEqual(g.toAct, 0)
        g.apply(.call)
        g.apply(.check)
        XCTAssertEqual(g.toAct, 1, "the dealer acts last after the flop")
    }

    func testIllegalActionsChangeNothing() {
        var g = HoldemGame(stacks: [1000, 1000], button: 1)
        g.startHand(deck: stacked(""))
        for bad in [Action.check, .raise(to: 39), .raise(to: 1001)] {
            XCTAssertFalse(g.apply(bad))
            XCTAssertEqual(g.toAct, 0)
            XCTAssertEqual(g.pot, 30)
        }
    }

    func testMinimumReraise() {
        var g = HoldemGame(stacks: [1000, 1000], button: 1)
        g.startHand(deck: stacked(""))
        g.apply(.raise(to: 100))
        XCTAssertEqual(g.legalActions?.raiseRange, 180...1000)
    }

    func testShortAllInDoesNotReopenBetting() {
        var g = HoldemGame(stacks: [1000, 130, 1000], button: 2)
        g.startHand(deck: stacked(""))
        g.apply(.raise(to: 100))
        g.apply(.raise(to: 130))  // only 30 more, not a full raise
        XCTAssertNotNil(g.legalActions?.raiseRange, "seat 2 has not acted yet, so it may raise")
        g.apply(.call)
        XCTAssertEqual(g.toAct, 0)
        XCTAssertEqual(g.legalActions?.toCall, 30)
        XCTAssertNil(g.legalActions?.raiseRange)
    }

    func testSidePots() {
        var g = HoldemGame(stacks: [100, 300, 1000], button: 2)
        g.startHand(deck: stacked("As Ad Ks Kd Qs Qd 2c 7h 9d 3s 4c"))
        g.apply(.raise(to: 100))
        g.apply(.raise(to: 300))
        g.apply(.call)
        XCTAssertTrue(g.isHandOver)
        XCTAssertEqual(g.players.map(\.stack), [300, 400, 700])
    }

    func testUncalledBetComesBack() {
        var g = HoldemGame(stacks: [1000, 200], button: 1)
        g.startHand(deck: stacked("2s 7d As Ad Kc Qh 9d 8s 3c"))
        g.apply(.raise(to: 1000))
        g.apply(.call)
        XCTAssertEqual(g.players.map(\.stack), [800, 400])
        XCTAssertTrue(g.takeEvents().contains(.uncalledReturned(player: 0, amount: 800)))
    }

    func testSplitPotOddChipGoesLeftOfDealer() {
        // Seat 1 is all in for a 5-chip small blind and loses; seats 0 and 2 tie.
        var g = HoldemGame(stacks: [1000, 5, 1000], button: 2)
        g.startHand(deck: stacked("Ah 3d 7c 8d Ad 3c As Ks Qd Jh 2c"))
        g.apply(.call)
        while !g.isHandOver { g.apply(.check) }
        // Main pot of 15 splits 8 and 7, side pot of 30 splits 15 and 15.
        XCTAssertEqual(g.players.map(\.stack), [1002, 0, 1003])
    }

    func testBlindsGoUp() {
        var g = HoldemGame(names: ["You", "A"])
        for _ in 0..<11 {
            g.startHand(deck: stacked(""))
            g.apply(.fold)
        }
        XCTAssertEqual(g.bigBlind, 30)
    }

    /// Random legal play, with all invariants checked after every action.
    func testRandomPlayConservesChips() {
        for seed in 0..<400 {
            var rng = SeededRNG(state: UInt64(seed))
            let count = Int.random(in: 2...6, using: &rng)
            let stacks = (0..<count).map { _ in Int.random(in: 1...600, using: &rng) }
            let total = stacks.reduce(0, +)
            var g = HoldemGame(stacks: stacks, button: Int.random(in: 0..<count, using: &rng))
            for _ in 0..<40 where !g.isGameOver {
                g.startHand(using: &rng)
                var steps = 0
                while !g.isHandOver {
                    let legal = g.legalActions!
                    var options: [Action] = [.fold, legal.canCheck ? .check : .call, legal.canCheck ? .check : .call]
                    if let r = legal.raiseRange {
                        options += [.raise(to: r.lowerBound), .raise(to: Int.random(in: r, using: &rng)), .raise(to: r.upperBound)]
                    }
                    XCTAssertTrue(g.apply(options.randomElement(using: &rng)!))
                    XCTAssertEqual(g.players.reduce(g.pot) { $0 + $1.stack }, total, "seed \(seed)")
                    XCTAssertTrue(g.players.allSatisfy { $0.stack >= 0 })
                    steps += 1
                    if steps > 500 { return XCTFail("hand never ended, seed \(seed)") }
                }
                let won = g.takeEvents().contains { if case .won = $0 { return true } else { return false } }
                XCTAssertTrue(won, "every hand has a winner")
            }
        }
    }

    func testSaveAndRestoreMidHand() throws {
        var rng = SeededRNG(state: 7)
        var g = HoldemGame(names: ["You", "A", "B"])
        g.startHand(using: &rng)
        g.apply(.call)
        var copy = try JSONDecoder().decode(HoldemGame.self, from: JSONEncoder().encode(g))
        for _ in 0..<20 where !g.isHandOver {
            let action: Action = g.legalActions!.canCheck ? .check : .call
            g.apply(action)
            copy.apply(action)
        }
        XCTAssertTrue(g.isHandOver)
        XCTAssertEqual(g.players, copy.players)
        XCTAssertEqual(g.board, copy.board)
    }
}

final class BotTests: XCTestCase {
    func testEquityIsSensible() {
        var rng = SeededRNG(state: 3)
        let aces = Bot.equity(hole: cards("As Ad"), board: [], opponents: 1, trials: 4000, using: &rng)
        XCTAssertEqual(aces, 0.85, accuracy: 0.03)
        let worst = Bot.equity(hole: cards("7s 2d"), board: [], opponents: 1, trials: 4000, using: &rng)
        XCTAssertEqual(worst, 0.35, accuracy: 0.03)
    }

    func testBotsFinishGamesWithLegalMoves() {
        DispatchQueue.concurrentPerform(iterations: 8) { seed in
            var rng = SeededRNG(state: UInt64(seed))
            var g = HoldemGame(names: ["You", "A", "B", "C"])
            var hands = 0
            while !g.isGameOver && hands < 200 {
                g.startHand(using: &rng)
                hands += 1
                while let seat = g.toAct {
                    let action = Bot.forSeat(seat).decide(BotView(g)!, using: &rng)
                    XCTAssertTrue(g.apply(action), "illegal \(action), seed \(seed)")
                }
            }
            XCTAssertTrue(g.isGameOver, "rising blinds should end every game")
        }
    }
}

/// Heads-up matches between skill levels, switching seats. Returns the share won by `a`.
func winRate(_ a: Skill, against b: Skill, games: Int) -> Double {
    let lock = NSLock()
    var wins = 0
    DispatchQueue.concurrentPerform(iterations: games) { index in
        var rng = SeededRNG(state: UInt64(index) &* 7919)
        var g = HoldemGame(names: ["A", "B"])
        let seatOfA = index % 2
        while !g.isGameOver {
            g.startHand(using: &rng)
            while let seat = g.toAct {
                // The same playing style on both sides, so only skill differs.
                let bot = Bot.forSeat(index / 2 % 5 + 1, skill: seat == seatOfA ? a : b)
                g.apply(bot.decide(BotView(g)!, using: &rng))
            }
        }
        if g.players[seatOfA].stack > 0 { lock.lock(); wins += 1; lock.unlock() }
    }
    return Double(wins) / Double(games)
}

final class SkillTests: XCTestCase {
    func testIntermediateBeatsBeginner() {
        let rate = winRate(.intermediate, against: .beginner, games: 200)
        print("intermediate v beginner", rate)
        XCTAssertGreaterThan(rate, 0.55)
    }

    func testExpertBeatsIntermediate() {
        let rate = winRate(.expert, against: .intermediate, games: 200)
        print("expert v intermediate", rate)
        XCTAssertGreaterThan(rate, 0.55)
    }

    func testTenPlayerTable() {
        var rng = SeededRNG(state: 5)
        var g = HoldemGame(names: ["You"] + (1...9).map { "P\($0)" })
        for _ in 0..<30 where !g.isGameOver {
            g.startHand(using: &rng)
            while let seat = g.toAct { XCTAssertTrue(g.apply(Bot.forSeat(seat, skill: .expert).decide(BotView(g)!, using: &rng))) }
            XCTAssertEqual(g.players.reduce(0) { $0 + $1.stack }, 10_000)
        }
    }
}

final class EarlyActionTests: XCTestCase {
    /// Seat 1 acts first, then seat 2, then the human on the small blind.
    private func dealtGame() -> HoldemGame {
        var g = HoldemGame(stacks: [1000, 1000, 1000, 1000], button: 2)
        g.startHand(deck: stacked(""))
        XCTAssertEqual(g.button, 3)
        XCTAssertEqual(g.toAct, 2)
        return g
    }

    func testEarlyFold() {
        var g = dealtGame()
        let early = EarlyAction(.checkOrFold, in: g)!
        g.apply(.call)
        g.apply(.call)
        XCTAssertEqual(g.toAct, 0)
        XCTAssertEqual(early.resolve(in: g), .act(.fold))
    }

    func testEarlyCallHoldsOnlyAtTheSamePrice() {
        var g = dealtGame()
        let early = EarlyAction(.checkOrCall, in: g)!
        g.apply(.call)
        var raised = g
        g.apply(.call)
        XCTAssertEqual(early.resolve(in: g), .act(.call))
        raised.apply(.raise(to: 100))
        XCTAssertEqual(raised.toAct, 0)
        XCTAssertEqual(early.resolve(in: raised), .cancelledByRaise)
    }

    func testEarlyFoldChecksWhenFree() {
        var g = HoldemGame(stacks: [1000, 1000, 1000], button: 0)  // the human is the big blind
        g.startHand(deck: stacked(""))
        let early = EarlyAction(.checkOrFold, in: g)!
        g.apply(.call)
        g.apply(.call)
        XCTAssertEqual(early.resolve(in: g), .act(.check))
    }

    func testNewCardsCancel() {
        var g = dealtGame()
        g.apply(.call)
        g.apply(.call)
        g.apply(.call)
        let early = EarlyAction(.checkOrFold, in: g)!
        g.apply(.check)
        XCTAssertEqual(g.street, .flop)
        XCTAssertEqual(g.toAct, 0)
        XCTAssertEqual(early.resolve(in: g), .cancelledByNewCards)
    }

    func testUnavailableOnOwnTurnOrAfterFolding() {
        var g = dealtGame()
        g.apply(.call)
        g.apply(.call)
        XCTAssertNil(EarlyAction(.checkOrFold, in: g))
        g.apply(.fold)
        XCTAssertNil(EarlyAction(.checkOrFold, in: g))
    }
}

final class NarratorTests: XCTestCase {
    func testOpeningIsSpokenInFull() {
        var g = HoldemGame(names: ["You", "Maya", "Theo"])
        g.startHand(deck: stacked("As Kh"))
        let n = Narrator()
        XCTAssertEqual(
            n.narrate(g.takeEvents(), in: g) + " " + n.turnPrompt(g),
            "Hand 1. You are the dealer. Maya posts the small blind, 10. Theo posts the big blind, 20. "
                + "Your cards: ace of spades, king of hearts. Your turn. 20 to call. Pot 30.")
    }

    func testKickersAreSpokenWhenHandsSoundTheSame() {
        var g = HoldemGame(names: ["You", "Maya"])
        g.startHand(deck: stacked("As Kh Ad Qh Ac 7d 5s 3h 2h"))
        g.apply(.raise(to: 1000))
        _ = g.takeEvents()
        g.apply(.call)
        let text = Narrator().narrate(g.takeEvents(), in: g)
        XCTAssertTrue(text.contains("You show ace of spades, king of hearts: pair of aces, with king, seven, five."), text)
        XCTAssertTrue(text.hasSuffix("You win 2000. Maya is out of chips."), text)
    }

    func testOpponentCardsStayHiddenUntilShown() {
        var g = HoldemGame(names: ["You", "Maya"])
        g.startHand(deck: stacked("As Kh Ad Qh"))
        let n = Narrator()
        XCTAssertFalse(n.playerLabel(g.players[1], in: g).contains("queen"))
        XCTAssertFalse(n.summary(g).contains("queen"))
        g.apply(.raise(to: 1000))
        g.apply(.fold)
        XCTAssertFalse(n.playerLabel(g.players[1], in: g).contains("queen"), "folded cards are never revealed")
        XCTAssertFalse(n.narrate(g.takeEvents(), in: g).contains("queen"))
    }

    /// Suit glyphs and card codes are for eyes only.
    func testSpeechNeverContainsSymbols() {
        var rng = SeededRNG(state: 11)
        var g = HoldemGame(names: ["You", "Maya", "Theo"])
        let n = Narrator()
        for _ in 0..<30 where !g.isGameOver {
            g.startHand(using: &rng)
            while let seat = g.toAct {
                let text = n.narrate(g.takeEvents(), in: g) + n.summary(g) + g.players.map { n.playerLabel($0, in: g) }.joined()
                XCTAssertFalse(text.contains { "♠♥♦♣_()[]".contains($0) }, text)
                g.apply(Bot.forSeat(seat).decide(BotView(g)!, using: &rng))
            }
        }
    }

    func testRaisePresetsStayLegal() {
        var g = HoldemGame(names: ["You", "Maya"], startingStack: 50)
        g.startHand(deck: stacked(""))
        let sizing = BetSizing(g)!
        for preset in BetSizing.Preset.allCases { XCTAssertTrue(sizing.range.contains(sizing.amount(for: preset))) }
        XCTAssertEqual(sizing.increased(50), 50)
        XCTAssertEqual(sizing.decreased(40), 40)
    }
}
