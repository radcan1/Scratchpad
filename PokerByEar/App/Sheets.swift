import PokerKit
import SwiftUI

/// Everything that was announced, newest hand first.
struct HistoryView: View {
    @Environment(GameModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            let hands = Dictionary(grouping: model.history, by: \.hand)
            List {
                ForEach(hands.keys.sorted(by: >), id: \.self) { hand in
                    Section("Hand \(hand)") {
                        ForEach(hands[hand] ?? []) { Text($0.text) }
                    }
                }
            }
            .overlay {
                if hands.isEmpty { ContentUnavailableView("No hands yet", systemImage: "list.bullet") }
            }
            .navigationTitle("History")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct SettingsView: View {
    @Environment(GameModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.briefSpeech) private var briefSpeech = false
    @AppStorage(SettingsKey.opponents) private var opponents = 3
    @AppStorage(SettingsKey.skill) private var skill = Skill.intermediate
    @State private var confirmingNewGame = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Brief announcements", isOn: $briefSpeech)
                } footer: {
                    Text("Leaves out the dealer, other players' blinds, returned chips and the pot on your turn.")
                }
                Section {
                    Picker("Opponents' skill", selection: $skill) {
                        ForEach(Skill.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Stepper("Opponents: \(opponents)", value: $opponents, in: 1...9)
                    Button("Start new game", role: .destructive) { confirmingNewGame = true }
                } footer: {
                    Text("Skill changes at once. A new number of opponents applies from the next new game.")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .alert("Start a new game?", isPresented: $confirmingNewGame) {
                Button("New game", role: .destructive) {
                    dismiss()
                    model.newGame()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your current game will be lost.")
            }
        }
    }
}

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    private let gestures = [
        "Two-finger double tap: check or call. After you fold it skips to the result, and between hands it deals the next one.",
        "Two-finger scrub, a quick Z shape: fold. If checking is free, it checks instead. The Fold button always folds.",
        "Three-finger swipe up: choose a raise. Swipe up or down with one finger to change the amount, then two-finger double tap to bet it, or two-finger scrub to cancel.",
        "Before your turn, the same double tap or scrub chooses early. Repeat it to change your mind. New cards cancel an early choice, and a raise cancels an early call.",
        "Going all in always asks you to confirm.",
    ]

    private let controls = [
        "The Summary button at the top left speaks your cards, the board, the pot and whose turn it is. Table summary is also in the actions of the last announcement, your cards and the board.",
        "Every gesture also has a button at the bottom. The middle one is always the next step, so you can leave VoiceOver on it.",
        "The first item on the table is the last thing announced, in case you missed it. History has everything before that.",
        "Use the Headings rotor to move between your cards, the board and the players.",
        "On a keyboard, Command 1 folds, Command 2 is the middle button, Command 3 raises, and Command S speaks the summary.",
    ]

    private let rules = [
        "Everyone gets two private cards. Five shared board cards follow: three on the flop, one on the turn and one on the river.",
        "There is a round of betting before the flop and after each step. Make the best five-card hand from all seven cards, or get everyone else to fold.",
        "Blinds are forced bets by the two players after the dealer. They go up every \(HoldemGame.handsPerLevel) hands.",
        "All chips are play money. You win the game by taking everyone's chips.",
    ]

    private let rankings = [
        "Straight flush: five in a row, same suit",
        "Four of a kind",
        "Full house: three of a kind and a pair",
        "Flush: five of the same suit",
        "Straight: five in a row",
        "Three of a kind",
        "Two pair",
        "Pair",
        "High card",
    ]

    var body: some View {
        NavigationStack {
            List {
                Section("Table gestures") { ForEach(gestures, id: \.self) { Text($0) } }
                Section("Other controls") { ForEach(controls, id: \.self) { Text($0) } }
                Section("Rules") { ForEach(rules, id: \.self) { Text($0) } }
                Section("Hands, best first") { ForEach(rankings, id: \.self) { Text($0) } }
            }
            .navigationTitle("Help")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
