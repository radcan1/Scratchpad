import PokerKit
import SwiftUI

/// The controls never move or disappear. The middle button is always the next sensible
/// step, so VoiceOver focus can rest on it for a whole game.
struct ActionBar: View {
    @Environment(GameModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var allInAction: Action?

    private var game: HoldemGame { model.game }

    var body: some View {
        VStack(spacing: 10) {
            raiseAmount
            presets
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button { model.act(.fold) } label: { label("Fold") }
                    .buttonStyle(.bordered)
                    .disabled(!model.isMyTurn)
                    .keyboardShortcut("1")
                Button(action: primaryAction) { label(primaryTitle) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!primaryEnabled)
                    .keyboardShortcut("2")
                Button { perform(.raise(to: model.raiseAmount)) } label: { label(raiseTitle) }
                    .buttonStyle(.bordered)
                    .disabled(model.sizing == nil)
                    .keyboardShortcut("3")
            }
        }
        .alert("Go all in?", isPresented: Binding(
            get: { allInAction != nil }, set: { if !$0 { allInAction = nil } }
        ), presenting: allInAction) { action in
            Button("All in") { model.act(action) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This bets all \(game.players[0].stack) of your chips.")
        }
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
    }

    // MARK: Raise amount

    /// One adjustable element for VoiceOver (swipe up or down); two buttons for touch.
    private var raiseAmount: some View {
        HStack {
            Button { step(up: false) } label: { Image(systemName: "minus").frame(width: 44, height: 44) }
            Text(model.sizing == nil ? "–" : "\(model.raiseAmount)")
                .font(.title2.bold().monospacedDigit())
                .frame(maxWidth: .infinity)
            Button { step(up: true) } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
        }
        .disabled(model.sizing == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Raise amount")
        .accessibilityValue(amountValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(up: true)
            case .decrement: step(up: false)
            @unknown default: break
            }
        }
    }

    private var amountValue: String {
        guard let sizing = model.sizing else { return "not available" }
        return model.raiseAmount == sizing.range.upperBound ? "\(model.raiseAmount), all in" : "\(model.raiseAmount)"
    }

    private func step(up: Bool) {
        guard let sizing = model.sizing else { return }
        model.setRaise(up ? sizing.increased(model.raiseAmount) : sizing.decreased(model.raiseAmount))
    }

    private var presets: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach(BetSizing.Preset.allCases, id: \.self) { preset in
                let amount = model.sizing?.amount(for: preset)
                Button { if let amount { model.setRaise(amount) } } label: {
                    Text(preset.rawValue)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .disabled(amount == nil)
                .accessibilityLabel("Set raise to \(preset.rawValue.lowercased())")
                .accessibilityValue(amount.map { "\($0)" } ?? "")
                .accessibilityAddTraits(amount != nil && amount == model.raiseAmount ? .isSelected : [])
            }
        }
    }

    private var raiseTitle: String {
        guard let sizing = model.sizing else { return "Raise" }
        if model.raiseAmount == sizing.range.upperBound { return "All in, \(model.raiseAmount)" }
        return game.legalActions?.isOpeningBet == true ? "Bet \(model.raiseAmount)" : "Raise to \(model.raiseAmount)"
    }

    // MARK: Primary button

    private var primaryTitle: String {
        if model.isMyTurn { return model.narrator.callLabel(game) }
        if game.isGameOver { return "New game" }
        if game.isHandOver { return "Next hand" }
        return model.canSkip ? "Skip to result" : "Waiting"
    }

    private var primaryEnabled: Bool { model.isMyTurn || game.isHandOver || model.canSkip }

    private func primaryAction() {
        if model.isMyTurn {
            perform(game.legalActions?.canCheck == true ? .check : .call)
        } else if game.isGameOver {
            model.newGame()
        } else if game.isHandOver {
            model.startHand()
        } else {
            model.skipToResult()
        }
    }

    /// Asks first when the action would commit every chip.
    private func perform(_ action: Action) {
        let me = game.players[0]
        let commitsAll: Bool
        switch action {
        case .raise(let to): commitsAll = to == me.bet + me.stack
        case .call: commitsAll = game.legalActions?.toCall == me.stack
        case .fold, .check: commitsAll = false
        }
        if commitsAll { allInAction = action } else { model.act(action) }
    }
}
