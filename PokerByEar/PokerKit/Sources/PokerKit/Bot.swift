/// Everything a computer player may know. It is built from public state plus the
/// bot's own cards, so a bot cannot peek at anyone else's hand.
public struct BotView: Sendable {
    public let seat: Int
    public let hole: [Card]
    public let board: [Card]
    public let pot: Int
    public let opponents: Int
    public let bet: Int
    public let bigBlind: Int
    public let legal: LegalActions

    public init?(_ game: HoldemGame) {
        guard let seat = game.toAct, let legal = game.legalActions else { return nil }
        self.seat = seat
        hole = game.players[seat].hole
        board = game.board
        pot = game.pot
        opponents = game.playersInHand.count - 1
        bet = game.players[seat].bet
        bigBlind = game.bigBlind
        self.legal = legal
    }
}

public enum Skill: String, CaseIterable, Codable, Sendable {
    case beginner = "Beginner"
    case intermediate = "Intermediate"
    case expert = "Expert"
}

public struct Bot: Sendable {
    /// How far below the pot odds the bot will still call (0 is disciplined).
    public let looseness: Double
    /// How often the bot raises a good hand, or bluffs, instead of just calling.
    public let aggression: Double
    /// How far the bot can misjudge its chance of winning, in either direction.
    var misjudgment = 0.0
    /// How strongly the bot discounts its hand when an opponent bets big.
    var caution = 0.0

    /// Each seat gets its own style, so opponents can be learned by ear.
    public static func forSeat(_ seat: Int, skill: Skill = .intermediate) -> Bot {
        let style = style(of: seat)
        switch skill {
        case .beginner:
            // Calls too much, raises too little and misreads hands.
            return Bot(looseness: style.looseness + 0.12, aggression: style.aggression * 0.4, misjudgment: 0.15)
        case .intermediate:
            return style
        case .expert:
            return Bot(looseness: style.looseness * 0.3, aggression: min(0.8, style.aggression + 0.25), caution: 0.12)
        }
    }

    private static func style(of seat: Int) -> Bot {
        let styles = [
            Bot(looseness: 0.02, aggression: 0.45),
            Bot(looseness: 0.10, aggression: 0.25),
            Bot(looseness: 0.00, aggression: 0.70),
            Bot(looseness: 0.07, aggression: 0.60),
            Bot(looseness: 0.03, aggression: 0.35),
        ]
        return styles[(seat + styles.count - 1) % styles.count]
    }

    public func decide<R: RandomNumberGenerator>(_ view: BotView, using rng: inout R) -> Action {
        var equity = Self.equity(hole: view.hole, board: view.board, opponents: view.opponents, using: &rng)
        if misjudgment > 0 { equity += Double.random(in: -misjudgment...misjudgment, using: &rng) }
        let fairShare = 1 / Double(view.opponents + 1)
        let potOdds = Double(view.legal.toCall) / Double(view.pot + view.legal.toCall)
        let roll = Double.random(in: 0..<1, using: &rng)

        if let range = view.legal.raiseRange {
            // Facing a bet, demand more: the bettor's hand is better than random.
            let pressure = min(0.2, Double(view.legal.toCall) / Double(max(view.pot, 1)) * 0.3)
            let strong = equity > min(0.85, fairShare * 1.45 + pressure)
            let bluff = view.legal.canCheck && roll < aggression * 0.12
            if (strong && roll < aggression + 0.2) || bluff {
                let base = view.bet + view.legal.toCall
                let fraction = Double.random(in: 0.5...0.9, using: &rng)
                let size = max(Double(view.bigBlind), Double(view.pot + view.legal.toCall) * fraction)
                let rounded = (base + Int(size)) / 10 * 10
                var target = min(max(rounded, range.lowerBound), range.upperBound)
                // Do not leave a token stack behind.
                if range.upperBound - target < view.bigBlind { target = range.upperBound }
                let isShove = target == range.upperBound && target > view.bigBlind * 8
                if !isShove || equity > max(0.6, fairShare * 1.6) { return .raise(to: target) }
            }
        }
        if view.legal.canCheck { return .check }
        // Random hands do not bet, so a large bet means the real chance is lower.
        let betSize = min(1, Double(view.legal.toCall) / Double(max(view.pot - view.legal.toCall, 1)))
        return equity + looseness - caution * betSize >= potOdds + 0.04 ? .call : .fold
    }

    /// Chance of winning against random hands, estimated by dealing out the rest of the cards.
    static func equity<R: RandomNumberGenerator>(
        hole: [Card], board: [Card], opponents: Int, trials: Int = 200, using rng: inout R
    ) -> Double {
        let known = Set(hole + board)
        var deck = Card.fullDeck.filter { !known.contains($0) }
        let missing = 5 - board.count
        let needed = missing + opponents * 2
        var won = 0.0
        for _ in 0..<trials {
            for i in 0..<needed { deck.swapAt(i, Int.random(in: i..<deck.count, using: &rng)) }
            let fullBoard = board + deck[0..<missing]
            let mine = HandValue(best: hole + fullBoard)
            var ties = 1.0
            var beaten = false
            for o in 0..<opponents {
                let start = missing + o * 2
                let theirs = HandValue(best: deck[start..<(start + 2)] + fullBoard)
                if theirs > mine { beaten = true; break }
                if theirs == mine { ties += 1 }
            }
            if !beaten { won += 1 / ties }
        }
        return won / Double(trials)
    }
}
