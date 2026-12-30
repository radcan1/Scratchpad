/// Turns game events and state into sentences for VoiceOver.
/// All speech lives here so it can be tested, and later translated, in one place.
public struct Narrator: Sendable {
    public var brief: Bool

    public init(brief: Bool = false) { self.brief = brief }

    public static func list(_ cards: [Card]) -> String {
        cards.map(\.spoken).joined(separator: ", ")
    }

    // MARK: Events

    public func narrate(_ events: [GameEvent], in game: HoldemGame) -> String {
        let shown = events.compactMap { event -> (Int, HandValue)? in
            guard case .shown(let seat, let cards) = event else { return nil }
            return (seat, HandValue(best: cards + game.board))
        }
        return events.compactMap { sentence(for: $0, in: game, shown: shown) }.joined(separator: " ")
    }

    private func sentence(for event: GameEvent, in game: HoldemGame, shown: [(Int, HandValue)]) -> String? {
        /// "You call" or "Maya calls".
        func does(_ seat: Int, _ you: String, _ they: String) -> String {
            seat == 0 ? "You \(you)" : "\(game.players[seat].name) \(they)"
        }

        switch event {
        case .blindsRaised(let small, let big):
            return "Blinds go up to \(small) and \(big)."
        case .handStarted(let number, let dealer):
            if brief { return "Hand \(number)." }
            return "Hand \(number). \(does(dealer, "are", "is")) the dealer."
        case .blindPosted(let seat, let amount, let big):
            if brief && seat != 0 { return nil }
            return "\(does(seat, "post", "posts")) the \(big ? "big" : "small") blind, \(amount)."
        case .dealt(let cards):
            return "Your cards: \(Self.list(cards))."
        case .folded(let seat):
            return "\(does(seat, "fold", "folds"))."
        case .checked(let seat):
            return "\(does(seat, "check", "checks"))."
        case .called(let seat, let amount, let allIn):
            return "\(does(seat, "call", "calls")) \(amount)\(allIn ? ", all in" : "")."
        case .raised(let seat, let to, let opening, let allIn):
            let verb = opening ? does(seat, "bet", "bets") : does(seat, "raise to", "raises to")
            return "\(verb) \(to)\(allIn ? ", all in" : "")."
        case .street(let street, let cards):
            return "\(street.spoken): \(Self.list(cards))."
        case .uncalledReturned(let seat, let amount):
            if brief { return nil }
            return "\(amount) uncalled \(amount == 1 ? "chip goes" : "chips go") back to \(seat == 0 ? "you" : game.players[seat].name)."
        case .shown(let seat, let cards):
            guard let value = shown.first(where: { $0.0 == seat })?.1 else { return nil }
            var text = value.spoken
            // "Pair of aces" against "pair of aces" is a mystery without the kickers.
            let sameSound = shown.contains { $0.0 != seat && $0.1.spoken == value.spoken && $0.1 != value }
            if sameSound, let kickers = value.spokenKickers { text += ", with \(kickers)" }
            return "\(does(seat, "show", "shows")) \(Self.list(cards)): \(text)."
        case .won(let seat, let amount, let sidePot, let split, _):
            let share = split ? does(seat, "split the pot and get", "splits the pot and gets") : does(seat, "win", "wins")
            return "\(share) \(amount)\(sidePot > 0 ? " from a side pot" : "")."
        case .eliminated(let seat):
            return "\(does(seat, "are", "is")) out of chips."
        }
    }

    // MARK: Prompts and summaries

    public func turnPrompt(_ game: HoldemGame) -> String {
        guard game.toAct == 0, let legal = game.legalActions else { return "" }
        let need = legal.canCheck ? "You can check." : "\(legal.toCall) to call\(allInCall(game) ? ", all in" : "")."
        return brief ? "Your turn. \(need)" : "Your turn. \(need) Pot \(game.pot)."
    }

    /// The whole situation in one go, for a player who has lost track.
    public func summary(_ game: HoldemGame) -> String {
        if game.isHandOver {
            return "The hand is over. You have \(game.players[0].stack) chips."
        }
        var parts: [String] = []
        let me = game.players[0]
        if me.folded {
            parts.append("You folded.")
        } else {
            parts.append("You have \(Self.list(me.hole)): \(HandValue(best: me.hole + game.board).spoken).")
        }
        parts.append(boardLabel(game) + ".")
        parts.append("Pot \(game.pot).")
        if let turn = game.toAct {
            if turn == 0, let legal = game.legalActions {
                parts.append(legal.canCheck ? "It is your turn and you can check." : "It is your turn, \(legal.toCall) to call.")
            } else {
                parts.append("Waiting for \(game.players[turn].name).")
            }
        }
        parts.append("Your stack is \(me.stack).")
        let others = game.playersInHand.filter { !$0.isHuman }.map(\.name)
        parts.append("Still in: \(others.joined(separator: ", ")).")
        return parts.joined(separator: " ")
    }

    // MARK: Early actions

    public func confirmation(of early: EarlyAction, in game: HoldemGame) -> String {
        let me = game.players[0]
        switch early.kind {
        case .checkOrFold:
            return "Folding early. You will check if it is free."
        case .checkOrCall:
            let cost = min(game.currentBet - me.bet, me.stack)
            return cost > 0 ? "Calling \(cost) early, unless someone raises." : "Checking early, unless someone bets."
        }
    }

    public func earlyCallLabel(_ game: HoldemGame) -> String {
        let me = game.players[0]
        let cost = min(game.currentBet - me.bet, me.stack)
        return cost > 0 ? "Call \(cost) early" : "Check early"
    }

    public func cancellation(_ outcome: EarlyAction.Outcome) -> String {
        switch outcome {
        case .act: return ""
        case .cancelledByNewCards: return "New cards, so your early choice is cancelled."
        case .cancelledByRaise: return "The bet went up, so your early choice is cancelled."
        }
    }

    // MARK: Element labels

    public func boardLabel(_ game: HoldemGame) -> String {
        game.board.isEmpty ? "No board cards yet" : "Board: \(Self.list(game.board))"
    }

    public func handLabel(_ game: HoldemGame) -> String {
        let me = game.players[0]
        guard !me.hole.isEmpty else { return "No cards" }
        return "Your cards: \(Self.list(me.hole))"
    }

    public func handStrength(_ game: HoldemGame) -> String {
        let me = game.players[0]
        guard !me.hole.isEmpty else { return "" }
        return me.folded ? "folded" : HandValue(best: me.hole + game.board).spoken
    }

    public func playerLabel(_ player: Player, in game: HoldemGame) -> String {
        var parts = [player.isHuman ? "You" : player.name]
        if player.stack == 0 && player.folded || (game.isHandOver && player.stack == 0) {
            return parts[0] + ", out"
        }
        parts.append(player.isAllIn && !game.isHandOver ? "all in" : "\(player.stack) chips")
        if player.bet > 0 { parts.append("bet \(player.bet)") }
        if player.id == game.button { parts.append("dealer") }
        if player.folded && game.handNumber > 0 { parts.append("folded") }
        if game.toAct == player.id { parts.append(player.isHuman ? "your turn" : "thinking") }
        if game.cardsShown && !player.folded && !player.isHuman {
            parts.append("showed \(Self.list(player.hole))")
        }
        return parts.joined(separator: ", ")
    }

    public func callLabel(_ game: HoldemGame) -> String {
        guard let legal = game.legalActions, !legal.canCheck else { return "Check" }
        return "Call \(legal.toCall)\(allInCall(game) ? ", all in" : "")"
    }

    private func allInCall(_ game: HoldemGame) -> Bool {
        guard let seat = game.toAct, let legal = game.legalActions else { return false }
        return legal.toCall > 0 && legal.toCall == game.players[seat].stack
    }
}
