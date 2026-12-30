public enum Street: Int, Codable, Sendable {
    case preflop, flop, turn, river

    public var spoken: String {
        switch self {
        case .preflop: return "Before the flop"
        case .flop: return "Flop"
        case .turn: return "Turn"
        case .river: return "River"
        }
    }
}

public enum Action: Equatable, Codable, Sendable {
    case fold, check, call
    /// Bet or raise so that the player's total bet on this street becomes `to`.
    case raise(to: Int)
}

public struct LegalActions: Equatable, Sendable {
    /// Chips needed to continue. Zero means checking is free. Never more than the player's stack.
    public let toCall: Int
    /// Allowed totals for a bet or raise, or nil when raising is not allowed.
    /// The lower bound can be below a full raise when the player can only go all in.
    public let raiseRange: ClosedRange<Int>?
    /// True when there is no bet yet, so a raise is properly called a bet.
    public let isOpeningBet: Bool

    public var canCheck: Bool { toCall == 0 }
}

public struct Player: Identifiable, Codable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public internal(set) var stack: Int
    public internal(set) var hole: [Card] = []
    public internal(set) var folded = true
    /// Chips bet on the current street.
    public internal(set) var bet = 0
    /// Chips put in over the whole hand.
    public internal(set) var committed = 0
    /// The table bet when this player last acted on this street; nil if they have not acted.
    var actedAtBet: Int?

    public var isHuman: Bool { id == 0 }
    public var isAllIn: Bool { !folded && stack == 0 }
    var canAct: Bool { !folded && stack > 0 }
}

public enum GameEvent: Equatable, Codable, Sendable {
    case blindsRaised(small: Int, big: Int)
    case handStarted(number: Int, dealer: Int)
    case blindPosted(player: Int, amount: Int, big: Bool)
    case dealt([Card])
    case folded(player: Int)
    case checked(player: Int)
    case called(player: Int, amount: Int, allIn: Bool)
    case raised(player: Int, to: Int, opening: Bool, allIn: Bool)
    case street(Street, newCards: [Card])
    case uncalledReturned(player: Int, amount: Int)
    case shown(player: Int, cards: [Card])
    /// `sidePot` is 0 for the main pot. `byFold` means nobody had to show cards.
    case won(player: Int, amount: Int, sidePot: Int, split: Bool, byFold: Bool)
    case eliminated(player: Int)
}

/// No-limit Texas Hold'em rules. A pure value type: no timing, no speech and no UI.
/// Player 0 is the human.
public struct HoldemGame: Codable, Sendable {
    public private(set) var players: [Player]
    public private(set) var button: Int
    public private(set) var board: [Card] = []
    public private(set) var street: Street = .preflop
    public private(set) var currentBet = 0
    /// Whose turn it is; nil between hands.
    public private(set) var toAct: Int?
    public private(set) var handNumber = 0
    public private(set) var smallBlind = 10
    public private(set) var bigBlind = 20
    /// True once live hands have been turned face up.
    public private(set) var cardsShown = false

    private var lastRaiseSize = 20
    private var deck: [Card] = []
    private var events: [GameEvent] = []

    public static let handsPerLevel = 10
    static let bigBlinds = [20, 30, 40, 60, 100, 150, 200, 300, 400, 600, 1000]

    public init(names: [String], startingStack: Int = 1000) {
        precondition((2...10).contains(names.count))
        players = names.enumerated().map { Player(id: $0.offset, name: $0.element, stack: startingStack) }
        button = names.count - 1
    }

    init(stacks: [Int], button: Int) {
        players = stacks.enumerated().map { Player(id: $0.offset, name: "P\($0.offset)", stack: $0.element) }
        self.button = button
    }

    // MARK: Queries

    public var pot: Int { players.reduce(0) { $0 + $1.committed } }
    public var isHandOver: Bool { toAct == nil }
    public var playersInHand: [Player] { players.filter { !$0.folded } }
    /// The game ends when the human is out of chips or has everyone else's.
    public var isGameOver: Bool {
        isHandOver && (players[0].stack == 0 || players.filter { $0.stack > 0 }.count == 1)
    }

    public var legalActions: LegalActions? {
        guard let toAct else { return nil }
        let p = players[toAct]
        let limit = p.bet + p.stack
        // A short all-in does not reopen betting for someone who has already acted.
        let reopened = p.actedAtBet.map { currentBet - $0 >= lastRaiseSize } ?? true
        let someoneCanRespond = players.contains { $0.id != toAct && $0.canAct }
        let canRaise = limit > currentBet && reopened && someoneCanRespond
        return LegalActions(
            toCall: min(currentBet - p.bet, p.stack),
            raiseRange: canRaise ? min(currentBet + lastRaiseSize, limit)...limit : nil,
            isOpeningBet: currentBet == 0
        )
    }

    public mutating func takeEvents() -> [GameEvent] {
        defer { events = [] }
        return events
    }

    // MARK: Playing

    public mutating func startHand<R: RandomNumberGenerator>(using rng: inout R) {
        startHand(deck: Card.fullDeck.shuffled(using: &rng))
    }

    /// Cards are dealt from the end of `deck`.
    mutating func startHand(deck: [Card]) {
        precondition(isHandOver && !isGameOver)
        self.deck = deck
        handNumber += 1
        updateBlinds()
        board = []
        street = .preflop
        cardsShown = false
        for i in players.indices {
            players[i].folded = players[i].stack == 0
            players[i].hole = []
            players[i].bet = 0
            players[i].committed = 0
            players[i].actedAtBet = nil
        }
        button = next(after: button) { !$0.folded }!
        events.append(.handStarted(number: handNumber, dealer: button))

        let headsUp = playersInHand.count == 2
        let small = headsUp ? button : next(after: button) { !$0.folded }!
        let big = next(after: small) { !$0.folded }!
        for (seat, amount, isBig) in [(small, smallBlind, false), (big, bigBlind, true)] {
            let paid = put(amount, by: seat)
            events.append(.blindPosted(player: seat, amount: paid, big: isBig))
        }
        currentBet = bigBlind
        lastRaiseSize = bigBlind

        for i in players.indices where !players[i].folded {
            players[i].hole = [self.deck.removeLast(), self.deck.removeLast()]
        }
        if !players[0].folded { events.append(.dealt(players[0].hole)) }
        advance(from: big)
    }

    /// Applies an action for the player whose turn it is. Returns false, changing nothing, if illegal.
    @discardableResult
    public mutating func apply(_ action: Action) -> Bool {
        guard let seat = toAct, let legal = legalActions else { return false }
        switch action {
        case .fold:
            players[seat].folded = true
            events.append(.folded(player: seat))
        case .check:
            guard legal.canCheck else { return false }
            events.append(.checked(player: seat))
        case .call:
            guard !legal.canCheck else { return false }
            put(legal.toCall, by: seat)
            events.append(.called(player: seat, amount: legal.toCall, allIn: players[seat].stack == 0))
        case .raise(let to):
            guard let range = legal.raiseRange, range.contains(to) else { return false }
            put(to - players[seat].bet, by: seat)
            // Only a full raise sets a new minimum; an all-in for less does not.
            lastRaiseSize = max(lastRaiseSize, to - currentBet)
            currentBet = to
            events.append(.raised(player: seat, to: to, opening: legal.isOpeningBet, allIn: players[seat].stack == 0))
        }
        players[seat].actedAtBet = currentBet
        advance(from: seat)
        return true
    }

    // MARK: Internals

    private mutating func updateBlinds() {
        let level = min((handNumber - 1) / Self.handsPerLevel, Self.bigBlinds.count - 1)
        guard bigBlind != Self.bigBlinds[level] else { return }
        bigBlind = Self.bigBlinds[level]
        smallBlind = bigBlind / 2
        events.append(.blindsRaised(small: smallBlind, big: bigBlind))
    }

    @discardableResult
    private mutating func put(_ amount: Int, by seat: Int) -> Int {
        let paid = min(amount, players[seat].stack)
        players[seat].stack -= paid
        players[seat].bet += paid
        players[seat].committed += paid
        return paid
    }

    private func next(after seat: Int, where matches: (Player) -> Bool) -> Int? {
        for offset in 1...players.count {
            let i = (seat + offset) % players.count
            if matches(players[i]) { return i }
        }
        return nil
    }

    private func needsToAct(_ p: Player) -> Bool {
        guard p.canAct else { return false }
        let others = players.filter { $0.id != p.id && !$0.folded }
        if !others.contains(where: { $0.canAct }) {
            // Everyone else is all in: act only if there is really something to call.
            return p.bet < others.map(\.bet).max() ?? 0
        }
        return p.actedAtBet == nil || p.bet < currentBet
    }

    private mutating func advance(from seat: Int) {
        toAct = nil
        if playersInHand.count == 1 { return finishHand() }
        var from = seat
        while true {
            if let actor = next(after: from, where: needsToAct) {
                toAct = actor
                return
            }
            guard let nextStreet = Street(rawValue: street.rawValue + 1) else { return finishHand() }
            street = nextStreet
            for i in players.indices {
                players[i].bet = 0
                players[i].actedAtBet = nil
            }
            currentBet = 0
            lastRaiseSize = bigBlind
            let cards = (0..<(nextStreet == .flop ? 3 : 1)).map { _ in deck.removeLast() }
            board += cards
            events.append(.street(nextStreet, newCards: cards))
            from = button
        }
    }

    private mutating func finishHand() {
        returnUncalledBet()
        let pots = makePots()
        let live = playersInHand
        let byFold = live.count == 1
        let seatOrder = (1...players.count).map { (button + $0) % players.count }

        if !byFold {
            cardsShown = true
            for seat in seatOrder where !players[seat].folded {
                events.append(.shown(player: seat, cards: players[seat].hole))
            }
        }
        var values: [Int: HandValue] = [:]
        if !byFold { for p in live { values[p.id] = HandValue(best: p.hole + board) } }

        // Side pots are settled first, the main pot last.
        for (index, pot) in pots.enumerated().reversed() {
            let best = pot.eligible.compactMap { values[$0] }.max()
            let winners = seatOrder.filter { pot.eligible.contains($0) && values[$0] == best }
            for (position, seat) in winners.enumerated() {
                // Odd chips go to the first winners to the left of the dealer.
                let share = pot.amount / winners.count + (position < pot.amount % winners.count ? 1 : 0)
                guard share > 0 else { continue }
                players[seat].stack += share
                events.append(.won(player: seat, amount: share, sidePot: index, split: winners.count > 1, byFold: byFold))
            }
        }
        for i in players.indices {
            if players[i].stack == 0 && players[i].committed > 0 { events.append(.eliminated(player: i)) }
            players[i].bet = 0
            players[i].committed = 0
        }
        currentBet = 0
    }

    private mutating func returnUncalledBet() {
        let sorted = players.sorted { $0.committed > $1.committed }
        let excess = sorted[0].committed - sorted[1].committed
        let seat = sorted[0].id
        guard excess > 0, !players[seat].folded else { return }
        players[seat].stack += excess
        players[seat].committed -= excess
        events.append(.uncalledReturned(player: seat, amount: excess))
    }

    private func makePots() -> [(amount: Int, eligible: [Int])] {
        var pots: [(amount: Int, eligible: [Int])] = []
        var floor = 0
        for level in Set(playersInHand.map(\.committed)).sorted() where level > floor {
            let amount = players.reduce(0) { $0 + min($1.committed, level) - min($1.committed, floor) }
            pots.append((amount, playersInHand.filter { $0.committed >= level }.map(\.id)))
            floor = level
        }
        // Folded chips above the highest live bet still belong to the last pot.
        let dead = players.reduce(0) { $0 + max(0, $1.committed - floor) }
        if dead > 0 {
            if pots.isEmpty { pots.append((0, playersInHand.map(\.id))) }
            pots[pots.count - 1].amount += dead
        }
        return pots
    }
}
