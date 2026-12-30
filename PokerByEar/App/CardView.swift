import PokerKit
import SwiftUI

/// A card for sighted and low-vision players. Always hidden from VoiceOver: the
/// enclosing row speaks all its cards as one element.
/// Each suit has its own colour as well as its own symbol.
struct CardView: View {
    /// Nil draws an empty place.
    let card: Card?

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(card == nil ? Color(.tertiarySystemFill) : .white)
            .strokeBorder(Color.gray, lineWidth: 1)
            .aspectRatio(0.72, contentMode: .fit)
            .overlay {
                if let card {
                    VStack(spacing: 0) {
                        Text(card.rank.symbol)
                        Text(card.suit.symbol)
                    }
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.4)
                    .foregroundStyle(card.suit.color)
                }
            }
            .accessibilityHidden(true)
    }
}

struct CardRow: View {
    let cards: [Card]
    let places: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<places, id: \.self) { i in
                CardView(card: i < cards.count ? cards[i] : nil)
                    .frame(maxWidth: 72)
            }
        }
    }
}

extension Suit {
    var color: Color {
        switch self {
        case .clubs: return Color(red: 0, green: 0.4, blue: 0.1)
        case .diamonds: return Color(red: 0, green: 0.25, blue: 0.75)
        case .hearts: return Color(red: 0.75, green: 0, blue: 0)
        case .spades: return .black
        }
    }
}
