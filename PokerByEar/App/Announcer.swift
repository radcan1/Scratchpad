import UIKit

/// Speaks through VoiceOver and waits for it to finish, so the game never runs
/// ahead of the player's ears.
@MainActor
final class Announcer: NSObject {
    private var finished = true

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(announcementDidFinish),
            name: UIAccessibility.announcementDidFinishNotification, object: nil)
    }

    @objc private func announcementDidFinish(_ note: Notification) { finished = true }

    /// Speaks without pausing the game: at once, or after current speech when `queued`.
    func say(_ text: String, queued: Bool = false) {
        post(text, queued: queued)
    }

    private func post(_ text: String, queued: Bool) {
        UIAccessibility.post(
            notification: .announcement,
            argument: NSAttributedString(string: text, attributes: [.accessibilitySpeechQueueAnnouncement: queued]))
    }

    /// Speaks after anything already being said, and returns once speech ends.
    /// Without VoiceOver, pauses briefly so that sighted players can follow.
    func speak(_ text: String) async {
        guard UIAccessibility.isVoiceOverRunning else {
            try? await Task.sleep(for: .milliseconds(900))
            return
        }
        // Let VoiceOver react to the button that was just activated; otherwise that
        // feedback cuts off the announcement.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }

        finished = false
        post(text, queued: true)

        // VoiceOver does not always report completion, so never wait forever.
        let deadline = ContinuousClock.now + .seconds(2 + Double(text.count) / 10)
        while !finished, !Task.isCancelled, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Lets the game move on without waiting for current speech.
    func stopWaiting() { finished = true }
}
