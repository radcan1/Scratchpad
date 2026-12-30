import PokerKit
import SwiftUI

struct TableView: View {
    private enum Sheet: String, Identifiable {
        case history, help, settings
        var id: String { rawValue }
    }

    @Environment(GameModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sheet: Sheet?

    private var game: HoldemGame { model.game }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(model.latest.isEmpty ? "Dealing" : model.latest)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAction(named: "Table summary") { model.speakSummary() }
                        .tableGestures(model)
                    yourHand
                    board
                    players
                    // At the largest text sizes a pinned bar would cover the table.
                    if typeSize.isAccessibilitySize { ActionBar() }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                if !typeSize.isAccessibilitySize {
                    ActionBar().padding().background(.bar)
                }
            }
            .navigationTitle(game.handNumber == 0 ? "Poker by Ear" : "Hand \(game.handNumber)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Summary", systemImage: "speaker.wave.2") { model.speakSummary() }
                        .keyboardShortcut("s")
                        .accessibilityHint("Speaks the whole table.")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("History", systemImage: "list.bullet") { sheet = .history }
                    Button("Help", systemImage: "questionmark.circle") { sheet = .help }
                    Button("Settings", systemImage: "gearshape") { sheet = .settings }
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .history: HistoryView()
                case .help: HelpView()
                case .settings: SettingsView()
                }
            }
        }
        // Covers the navigation bar, which is outside the table's own elements.
        .accessibilityAction(.magicTap) { model.primaryGesture() }
        .accessibilityAction(.escape) { model.foldGesture() }
    }

    private var yourHand: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your cards").font(.headline)
            CardRow(cards: game.players[0].hole, places: 2)
            Text(model.narrator.handStrength(game)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.narrator.handLabel(game))
        .accessibilityValue(model.narrator.handStrength(game))
        .accessibilityAddTraits(.isHeader)
        .accessibilityAction(named: "Table summary") { model.speakSummary() }
        .tableGestures(model)
    }

    private var board: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Board").font(.headline)
                CardRow(cards: game.board, places: 5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.narrator.boardLabel(game))
            .accessibilityAddTraits(.isHeader)
            .accessibilityAction(named: "Table summary") { model.speakSummary() }
            .tableGestures(model)
            Text("Pot \(game.pot)").font(.title3.bold()).tableGestures(model)
        }
    }

    private var players: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Players").font(.headline).accessibilityAddTraits(.isHeader).tableGestures(model)
            ForEach(game.players) { player in
                PlayerRow(player: player, game: game)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(model.narrator.playerLabel(player, in: game))
                    .tableGestures(model)
            }
        }
    }
}

private struct PlayerRow: View {
    let player: Player
    let game: HoldemGame

    private var status: String {
        var parts: [String] = []
        if player.id == game.button { parts.append("Dealer") }
        if player.folded && player.stack > 0 { parts.append("Folded") }
        if player.isAllIn && !game.isHandOver { parts.append("All in") }
        if player.bet > 0 { parts.append("Bet \(player.bet)") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if game.toAct == player.id { Image(systemName: "arrowtriangle.right.fill") }
                Text(player.name).bold()
                Spacer()
                Text("\(player.stack)").monospacedDigit()
            }
            if !status.isEmpty { Text(status).font(.subheadline) }
            if game.cardsShown && !player.folded && !player.isHuman {
                CardRow(cards: player.hole, places: 2).frame(maxHeight: 64, alignment: .leading)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }
}
