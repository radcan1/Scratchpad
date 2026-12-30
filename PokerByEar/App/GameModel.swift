import Observation
import PokerKit
import UIKit

enum SettingsKey {
    static let briefSpeech = "briefSpeech"
    static let opponents = "opponents"
    static let skill = "skill"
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
    private static let botNames = ["Maya", "Theo", "Priya", "Sam", "Nora", "Leo", "Grace", "Omar", "Ruby"]

    private(set) var game: HoldemGame
    private(set) var history: [LogEntry]
    /// The most recent announcement, kept on screen so it can be read again.
    private(set) var latest = ""
    private(set) var isSkipping = false
    private(set) var raiseAmount = 0
    /// What to do when the turn comes round, chosen in advance.
    private(set) var earlyAction: EarlyAction?
    /// True after the raise gesture, while the amount is being chosen.
    private(set) var isChoosingRaise = false
    /// An action that would bet every chip, waiting for confirmation.
    var pendingAllIn: Action?

    @ObservationIgnored private let announcer = Announcer()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var hasBegun = false
    @ObservationIgnored private var turnBegan = ContinuousClock.now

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

    var canActEarly: Bool {
        !game.isHandOver && !isMyTurn && !game.players[0].folded && game.players[0].stack > 0
    }

    private var skill: Skill {
        UserDefaults.standard.string(forKey: SettingsKey.skill).flatMap(Skill.init(rawValue:)) ?? .intermediate
    }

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
        guard isMyTurn, !turnJustBegan, game.apply(action) else { return }
        isChoosingRaise = false
        run()
    }

    /// The turn can arrive while a gesture meant for something else is still being made.
    /// Until its announcement has started, the player cannot know the price.
    private var turnJustBegan: Bool { ContinuousClock.now - turnBegan < .milliseconds(700) }

    /// Acts, but asks first when that would commit every chip.
    func perform(_ action: Action) {
        let me = game.players[0]
        let commitsAll: Bool
        switch action {
        case .raise(let to): commitsAll = to == me.bet + me.stack
        case .call: commitsAll = game.legalActions?.toCall == me.stack
        case .fold, .check: commitsAll = false
        }
        if commitsAll {
            if !turnJustBegan { pendingAllIn = action }
        } else {
            act(action)
        }
    }

    /// The next sensible step: check or call now or early, skip ahead, or start a hand.
    func primaryAction() {
        if isMyTurn {
            perform(game.legalActions?.canCheck == true ? .check : .call)
        } else if canActEarly {
            toggleEarly(.checkOrCall)
        } else if game.isGameOver {
            newGame()
        } else if game.isHandOver {
            startHand()
        } else {
            skipToResult()
        }
    }

    func foldAction() {
        if isMyTurn { act(.fold) } else { toggleEarly(.checkOrFold) }
    }

    /// Choosing the same thing twice takes it back.
    private func toggleEarly(_ kind: EarlyAction.Kind) {
        if earlyAction?.kind == kind {
            earlyAction = nil
            announcer.say("Early choice cancelled.")
        } else if let early = EarlyAction(kind, in: game) {
            earlyAction = early
            announcer.say(narrator.confirmation(of: early, in: game))
        }
    }

    // MARK: VoiceOver gestures

    /// Two-finger double tap.
    func primaryGesture() {
        guard pendingAllIn == nil else { return }
        if isChoosingRaise {
            perform(.raise(to: raiseAmount))
        } else if isMyTurn || canActEarly || game.isHandOver || canSkip {
            primaryAction()
        } else {
            speakSummary()
        }
    }

    /// Two-finger scrub. Never folds a hand that could be checked for free.
    func foldGesture() {
        guard pendingAllIn == nil else { return }
        if isChoosingRaise {
            isChoosingRaise = false
            announcer.say("Raise cancelled.")
        } else if isMyTurn {
            act(game.legalActions?.canCheck == true ? .check : .fold)
        } else if canActEarly {
            toggleEarly(.checkOrFold)
        } else {
            announcer.say("Nothing to fold.")
        }
    }

    /// Three-finger swipe up. Only opens the amount; nothing is bet yet.
    func raiseGesture() {
        guard pendingAllIn == nil else { return }
        guard sizing != nil else {
            announcer.say(isMyTurn ? "You cannot raise now." : "You can raise when it is your turn.")
            return
        }
        isChoosingRaise = true
        guard !narrator.brief else { return }
        Task {
            // Let VoiceOver read the amount first.
            try? await Task.sleep(for: .milliseconds(600))
            guard isChoosingRaise else { return }
            announcer.say("Two-finger double tap to bet it, or two-finger scrub to cancel.", queued: true)
        }
    }

    func startHand() {
        guard game.isHandOver, !game.isGameOver else { return }
        earlyAction = nil
        var rng = SystemRandomNumberGenerator()
        game.startHand(using: &rng)
        run()
    }

    func newGame() {
        loop?.cancel()
        isSkipping = false
        pendingAllIn = nil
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
        /// Narration still to be spoken, because an early action followed it at once.
        var carried = ""
        while !Task.isCancelled {
            var text = narrator.narrate(game.takeEvents(), in: game)
            if !text.isEmpty { history.append(LogEntry(hand: game.handNumber, text: text)) }
            save()
            text = [carried, text].filter { !$0.isEmpty }.joined(separator: " ")
            carried = ""

            guard let seat = game.toAct else {
                isSkipping = false
                earlyAction = nil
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
                if let early = earlyAction {
                    earlyAction = nil
                    let outcome = early.resolve(in: game)
                    if case .act(let action) = outcome {
                        if action == .call, game.legalActions?.toCall == game.players[0].stack {
                            text += " Calling now is all in, so it needs your confirmation."
                        } else {
                            game.apply(action)
                            carried = text
                            continue
                        }
                    }
                    text = [text, narrator.cancellation(outcome)].filter { !$0.isEmpty }.joined(separator: " ")
                }
                turnBegan = .now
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
            let bot = Bot.forSeat(seat, skill: skill)
            let action = await Task.detached {
                var rng = SystemRandomNumberGenerator()
                return bot.decide(view, using: &rng)
            }.value
            guard !Task.isCancelled else { return }
            game.apply(action)
        }
    }

    private func resetRaiseAmount() {
        isChoosingRaise = false
        raiseAmount = sizing?.range.lowerBound ?? 0
    }

    private func save() {
        if history.count > 300 { history.removeFirst(history.count - 300) }
        if let data = try? JSONEncoder().encode(Saved(game: game, history: history)) {
            UserDefaults.standard.set(data, forKey: Self.saveKey)
        }
    }
}
