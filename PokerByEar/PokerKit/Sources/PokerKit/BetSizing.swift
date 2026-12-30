/// The raise amounts offered to the player, kept within the legal range.
public struct BetSizing: Equatable, Sendable {
    public enum Preset: String, CaseIterable, Sendable {
        case minimum = "Minimum"
        case halfPot = "Half pot"
        case pot = "Pot"
        case allIn = "All in"
    }

    public let range: ClosedRange<Int>
    let step: Int
    let base: Int
    let potAfterCall: Int

    public init?(_ game: HoldemGame) {
        guard let range = game.legalActions?.raiseRange else { return nil }
        self.range = range
        step = game.bigBlind
        base = game.currentBet
        potAfterCall = game.pot + game.legalActions!.toCall
    }

    public func amount(for preset: Preset) -> Int {
        switch preset {
        case .minimum: return range.lowerBound
        case .halfPot: return clamp(base + potAfterCall / 2)
        case .pot: return clamp(base + potAfterCall)
        case .allIn: return range.upperBound
        }
    }

    public func increased(_ amount: Int) -> Int { clamp(amount + step) }
    public func decreased(_ amount: Int) -> Int { clamp(amount - step) }

    func clamp(_ amount: Int) -> Int { min(max(amount, range.lowerBound), range.upperBound) }
}
