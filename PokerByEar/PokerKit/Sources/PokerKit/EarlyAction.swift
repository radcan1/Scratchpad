/// A decision made before the player's turn. It holds only while nothing important has
/// changed: a new street cancels it, and a raise cancels an early call.
public struct EarlyAction: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Checks when that is free, otherwise folds.
        case checkOrFold
        /// Checks or calls, but only at the price seen when it was chosen.
        case checkOrCall
    }

    public enum Outcome: Equatable, Sendable {
        case act(Action)
        case cancelledByNewCards
        case cancelledByRaise
    }

    public let kind: Kind
    let street: Street
    let bet: Int

    /// Nil when the human cannot act later in this hand, or it is already their turn.
    public init?(_ kind: Kind, in game: HoldemGame) {
        let me = game.players[0]
        guard let toAct = game.toAct, toAct != 0, !me.folded, me.stack > 0 else { return nil }
        self.kind = kind
        street = game.street
        bet = game.currentBet
    }

    /// What to do now that it is the human's turn.
    public func resolve(in game: HoldemGame) -> Outcome {
        if game.street != street { return .cancelledByNewCards }
        if game.legalActions?.canCheck == true { return .act(.check) }
        switch kind {
        case .checkOrFold: return .act(.fold)
        case .checkOrCall: return game.currentBet == bet ? .act(.call) : .cancelledByRaise
        }
    }
}
