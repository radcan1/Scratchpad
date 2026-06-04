import AppKit

// MARK: - Custom text view

final class ScratchTextView: NSTextView {

    // ── Font size ─────────────────────────────────────────────────────────
    private static let sizeKey = "scratchpad.fontSize"
    private static let defaultSize: CGFloat = 20
    private static let minSize: CGFloat = 10
    private static let maxSize: CGFloat = 60

    static func storedSize() -> CGFloat {
        let v = UserDefaults.standard.double(forKey: sizeKey)
        return v > 0 ? CGFloat(v) : defaultSize
    }

    private func applySize(_ size: CGFloat) {
        let clamped = min(Self.maxSize, max(Self.minSize, size))
        UserDefaults.standard.set(Double(clamped), forKey: Self.sizeKey)
        font = NSFont.monospacedSystemFont(ofSize: clamped, weight: .regular)

        // Tell VoiceOver the new size
        NSAccessibility.post(
            element: self,
            notification: .announcementRequested,
            userInfo: [
                NSAccessibility.NotificationUserInfoKey.announcement: "Font size \(Int(clamped))",
                NSAccessibility.NotificationUserInfoKey.priority: NSAccessibilityPriorityLevel.medium.rawValue
            ]
        )
    }

    // ── Keyboard ──────────────────────────────────────────────────────────
    override func keyDown(with event: NSEvent) {
        let cmd = event.modifierFlags.contains(.command)
        switch (cmd, Int(event.keyCode)) {
        case (true, 0):     // Cmd+A — select all
            selectAll(nil)
        case (true, 24):    // Cmd+= / Cmd++ — larger
            applySize(Self.storedSize() + 2)
        case (true, 27):    // Cmd+- — smaller
            applySize(Self.storedSize() - 2)
        default:
            super.keyDown(with: event)
        }
    }

    // Delete / Backspace with an active selection removes the whole selection.
    override func deleteBackward(_ sender: Any?) {
        if selectedRange().length > 0 {
            insertText("", replacementRange: selectedRange())
        } else {
            super.deleteBackward(sender)
        }
    }
}

// MARK: - Window controller

final class ScratchpadWindowController: NSWindowController, NSTextViewDelegate {
    private var textView: ScratchTextView!
    private let store = FileStore()
    private var saveTimer: Timer?
    private var keyMonitor: Any?
    private var currentNote: Int = 1

    // Virtual key codes for 1–5
    private static let noteKeyCodes: [Int: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5]

    override init(window: NSWindow?) { super.init(window: window) }
    required init?(coder: NSCoder) { fatalError() }

    convenience init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )
        panel.title = "Scratchpad — Note 1"
        panel.center()
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces]
        panel.isMovableByWindowBackground = true

        self.init(window: panel)
        buildTextView()
        installEscapeKey()
    }

    // MARK: - Setup

    private func buildTextView() {
        guard let contentView = window?.contentView else { return }

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let tv = ScratchTextView(frame: NSRect.zero, textContainer: container)
        tv.autoresizingMask = NSView.AutoresizingMask([.width])
        tv.isEditable = true
        tv.isSelectable = true
        tv.allowsUndo = true
        tv.isRichText = false
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.minSize = NSSize.zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.font = NSFont.monospacedSystemFont(ofSize: ScratchTextView.storedSize(), weight: .regular)
        tv.textContainerInset = NSSize(width: 16, height: 16)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.backgroundColor = NSColor.textBackgroundColor
        tv.textColor = NSColor.textColor
        tv.delegate = self
        tv.setAccessibilityLabel("Markdown scratchpad")
        tv.setAccessibilityRoleDescription("text editor")

        scrollView.documentView = tv
        contentView.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: contentView.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])

        self.textView = tv
    }

    private func installEscapeKey() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Escape
                self.hide()
                return nil
            }
            if event.modifierFlags.contains(.command),
               let noteIndex = Self.noteKeyCodes[Int(event.keyCode)] {
                self.switchToNote(noteIndex)
                return nil
            }
            return event
        }
    }

    private func switchToNote(_ index: Int) {
        guard index != currentNote else { return }
        flush()
        currentNote = index
        textView.string = store.load(note: currentNote)
        window?.title = "Scratchpad — Note \(currentNote)"
        window?.makeFirstResponder(textView)
        NSAccessibility.post(element: textView as Any, notification: .focusedUIElementChanged)
    }

    // MARK: - Visibility

    func toggle() { window?.isVisible == true ? hide() : show() }

    func show() {
        textView.string = store.load(note: currentNote)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        // Wait one run-loop tick for the window to be on screen, then a further
        // 150 ms for VoiceOver to register the app activation — without the
        // delay VoiceOver's virtual cursor stays locked in the previous app.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self.textView)

            // 1. Tell VoiceOver our app is now active.
            NSAccessibility.post(element: NSApp as Any, notification: .applicationActivated)
            // 2. Tell it which window is key.
            if let win = self.window {
                NSAccessibility.post(element: win, notification: .focusedWindowChanged)
            }
            // 3. Tell it exactly which element has keyboard focus — this is
            //    what moves the VoiceOver cursor into the text view.
            NSAccessibility.post(element: self.textView as Any, notification: .focusedUIElementChanged)
        }
    }

    func hide() {
        flush()
        window?.orderOut(nil)
    }

    // MARK: - Persistence

    private func flush() {
        saveTimer?.invalidate()
        saveTimer = nil
        store.save(textView.string, note: currentNote)
    }

    func textDidChange(_ notification: Notification) {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.store.save(self.textView.string, note: self.currentNote)
        }
    }

    deinit {
        keyMonitor.map { NSEvent.removeMonitor($0) }
        flush()
    }
}
