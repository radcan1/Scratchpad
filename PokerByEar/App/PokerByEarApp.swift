import SwiftUI

@main
struct PokerByEarApp: App {
    @State private var model = GameModel()

    var body: some Scene {
        WindowGroup {
            TableView()
                .environment(model)
                .task { await model.begin() }
        }
    }
}
