public enum HandCategory: Int, CaseIterable, Sendable {
    case highCard, pair, twoPair, threeOfAKind, straight, flush, fullHouse, fourOfAKind, straightFlush
}

/// The best five-card hand available in a set of up to seven cards.
/// `score` packs the category and five rank nibbles, so hands compare as integers.
public struct HandValue: Comparable, Sendable {
    public let score: Int

    public static func < (a: HandValue, b: HandValue) -> Bool { a.score < b.score }

    public var category: HandCategory { HandCategory(rawValue: score >> 20)! }

    private func rank(_ position: Int) -> Rank? { Rank(rawValue: (score >> (16 - 4 * position)) & 15) }

    private init(_ category: HandCategory, _ ranks: [Int]) {
        var value = category.rawValue
        for i in 0..<5 { value = value << 4 | (i < ranks.count ? ranks[i] : 0) }
        score = value
    }

    /// Also accepts fewer than five cards, so a starting pair can be described before the flop.
    public init(best cards: [Card]) {
        precondition((1...7).contains(cards.count))
        var counts = [Int](repeating: 0, count: 15)
        var suitMasks = [0, 0, 0, 0]
        var mask = 0
        for card in cards {
            counts[card.rank.rawValue] += 1
            suitMasks[card.suit.rawValue] |= 1 << card.rank.rawValue
            mask |= 1 << card.rank.rawValue
        }

        let flushMask = suitMasks.first { $0.nonzeroBitCount >= 5 }
        if let flushMask, let high = Self.straightHigh(flushMask) {
            self.init(.straightFlush, [high])
            return
        }

        var quads = 0, trips = 0, pairs: [Int] = []
        for rank in stride(from: 14, through: 2, by: -1) {
            switch counts[rank] {
            case 4: quads = max(quads, rank)
            case 3 where trips == 0: trips = rank
            case 2, 3: pairs.append(rank)
            default: break
            }
        }

        if quads > 0 {
            self.init(.fourOfAKind, [quads] + Self.top(1, of: mask, excluding: [quads]))
        } else if trips > 0, let pair = pairs.first {
            self.init(.fullHouse, [trips, pair])
        } else if let flushMask {
            self.init(.flush, Self.top(5, of: flushMask))
        } else if let high = Self.straightHigh(mask) {
            self.init(.straight, [high])
        } else if trips > 0 {
            self.init(.threeOfAKind, [trips] + Self.top(2, of: mask, excluding: [trips]))
        } else if pairs.count >= 2 {
            let two = Array(pairs.prefix(2))
            self.init(.twoPair, two + Self.top(1, of: mask, excluding: two))
        } else if let pair = pairs.first {
            self.init(.pair, [pair] + Self.top(3, of: mask, excluding: [pair]))
        } else {
            self.init(.highCard, Self.top(5, of: mask))
        }
    }

    private static func straightHigh(_ mask: Int) -> Int? {
        let m = mask & (1 << 14) != 0 ? mask | 2 : mask  // the ace also plays low
        for high in stride(from: 14, through: 5, by: -1) where (m >> (high - 4)) & 31 == 31 {
            return high
        }
        return nil
    }

    private static func top(_ n: Int, of mask: Int, excluding: [Int] = []) -> [Int] {
        var result: [Int] = []
        for rank in stride(from: 14, through: 2, by: -1)
        where result.count < n && mask & (1 << rank) != 0 && !excluding.contains(rank) {
            result.append(rank)
        }
        return result
    }

    /// For example "two pair, kings and sevens".
    public var spoken: String {
        guard let first = rank(0) else { return "" }
        switch category {
        case .highCard: return "\(first.spoken) high"
        case .pair: return "pair of \(first.plural)"
        case .twoPair: return "two pair, \(first.plural) and \(rank(1)!.plural)"
        case .threeOfAKind: return "three \(first.plural)"
        case .straight: return "straight, \(first.spoken) high"
        case .flush: return "flush, \(first.spoken) high"
        case .fullHouse: return "full house, \(first.plural) full of \(rank(1)!.plural)"
        case .fourOfAKind: return "four \(first.plural)"
        case .straightFlush: return first == .ace ? "royal flush" : "straight flush, \(first.spoken) high"
        }
    }

    /// Kickers, spoken only when two hands otherwise sound identical.
    public var spokenKickers: String? {
        let start: Int
        switch category {
        case .highCard, .pair, .threeOfAKind, .fourOfAKind, .flush: start = 1
        case .twoPair: start = 2
        default: return nil
        }
        let names = (start..<5).compactMap { rank($0)?.spoken }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }
}
