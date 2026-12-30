import Observation
import PokerKit
import UIKit

enum SettingsKey {
    static let briefSpeech = "briefSpeech"
    static let opponents = "opponents"
}

struct LogEntry: Identifiable, Codable {
    var id = UUID()
    let hand: Int
    let text: String
}

/// Runs the table: plays the computer opponents, paces the game to speech and saves progress.
@MainActor
@Observable
final class GameModel {
    private struct Saved: Codable {
        let game: HoldemGame
        let history: [LogEntry]
    }

    private static let saveKey = "savedGame"
    private static let botNames = ["Maya", "Theo", "Priya", "Sam", "Nora"]

    private(set) var game: HoldemGame
    private(set) var history: [LogEntry]
    /// The most recent announcement, kept on screen so it can be read again.
    private(set) var latest = ""
    private(set) var isSkipping = false
    private(set) var raiseAmount = 0

    @ObservationIgnored private let announcer = Announcer()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var hasBegun = false

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.saveKey),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            game = saved.game
            history = saved.history
        } else {
            game = Self.freshGame()
            history = []
        }
    }

    private static func freshGame() -> HoldemGame {
        let stored = UserDefaults.standard.integer(forKey: SettingsKey.opponents)
        let opponents = stored == 0 ? 3 : min(max(stored, 1), botNames.count)
        return HoldemGame(names: ["You"] + botNames.prefix(opponents))
    }

    // MARK: State for the views

    var narrator: Narrator { Narrator(brief: UserDefaults.standard.bool(forKey: SettingsKey.briefSpeech)) }
    var isMyTurn: Bool { game.toAct == 0 }
    var sizing: BetSizing? { isMyTurn ? BetSizing(game) : nil }
    var canSkip: Bool { !game.isHandOver && game.players[0].folded && !isSkipping }

    // MARK: Player input

    func begin() async {
        guard !hasBegun else { return }
        hasBegun = true
        // VoiceOver announces the screen first; speak after it.
        try? await Task.sleep(for: .seconds(1))
        if game.handNumber == 0 {
            startHand()
        } else {
            let text = "Welcome back. " + narrator.summary(game)
            latest = text
            announcer.say(text)
            if !game.isHandOver && !isMyTurn { run() }
            resetRaiseAmount()
        }
    }

    func act(_ action: Action) {
        guard isMyTurn, game.apply(action) else { return }
        run()
    }

    func startHand() {
        guard game.isHandOver, !game.isGameOver else { return }
        var rng = SystemRandomNumberGenerator()
        game.startHand(using: &rng)
        run()
    }

    func newGame() {
        loop?.cancel()
        isSkipping = false
        history = []
        game = Self.freshGame()
        startHand()
    }

    /// After folding, plays out the rest of the hand and announces only how it ended.
    func skipToResult() {
        guard canSkip else { return }
        isSkipping = true
        announcer.stopWaiting()
    }

    func speakSummary() { announcer.say(narrator.summary(game)) }

    func setRaise(_ amount: Int) { raiseAmount = amount }

    // MARK: Game loop

    private func run() {
        loop?.cancel()
        loop = Task { await play() }
    }

    /// Plays until the human has to act or the hand ends.
    private func play() async {
        while !Task.isCancelled {
            var text = narrator.narrate(game.takeEvents(), in: game)
            if !text.isEmpty { history.append(LogEntry(hand: game.handNumber, text: text)) }
            save()

            guard let seat = game.toAct else {
                isSkipping = false
                if game.isGameOver {
                    text += game.players[0].stack > 0 ? " You win the game! Congratulations." : " Game over."
                } else {
                    text += " You have \(game.players[0].stack) chips."
                }
                latest = text
                await announcer.speak(text)
                return
            }
            if seat == 0 {
                resetRaiseAmount()
                text = [text, narrator.turnPrompt(game)].filter { !$0.isEmpty }.joined(separator: " ")
                latest = text
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                await announcer.speak(text)
                return
            }

            if !text.isEmpty { latest = text }
            if !isSkipping && !text.isEmpty { await announcer.speak(text) }

            guard !Task.isCancelled, let view = BotView(game) else { return }
            let action = await Task.detached {
                var rng = SystemRandomNumberGenerator()
                return Bot.forSeat(seat).decide(view, using: &rng)
            }.value
            guard !Task.isCancelled else { return }
            game.apply(action)
        }
    }

    private func resetRaiseAmount() { raiseAmount = sizing?.range.lowerBound ?? 0 }

    private func save() {
        if history.count > 300 { history.removeFirst(history.count - 300) }
        if let data = try? JSONEncoder().encode(Saved(game: game, history: history)) {
            UserDefaults.standard.set(data, forKey: Self.saveKey)
        }
    }
}
