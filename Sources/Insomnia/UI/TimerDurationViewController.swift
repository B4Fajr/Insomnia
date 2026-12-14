import AppKit

/// The native editor takes keyboard input, including paste, below the menu bar.
@MainActor
final class TimerDurationViewController: NSViewController, NSTextFieldDelegate {
    private let field = NSTextField(string: "")
    private let decrease = NSButton(title: "−", target: nil, action: nil)
    private let increase = NSButton(title: "+", target: nil, action: nil)
    private let set = NSButton(title: "Set", target: nil, action: nil)
    private let error = NSTextField(labelWithString: "Couldn’t start")
    private var defaultDuration: TimeInterval?
    private var maximum = SessionMath.minimumDuration
    var onSet: ((TimeInterval) -> Void)?
    var onCancel: (() -> Void)?

    var text: String { field.stringValue }

    override func loadView() {
        field.delegate = self
        field.setAccessibilityLabel("Timer duration")
        field.toolTip = "Enter minutes or a duration such as 1h 30m."
        field.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        field.alignment = .center
        field.lineBreakMode = .byTruncatingTail

        configure(decrease, action: #selector(stepDown), label: "Subtract five minutes")
        configure(increase, action: #selector(stepUp), label: "Add five minutes")
        configure(set, action: #selector(apply), label: "Set timer duration")
        decrease.toolTip = "Subtract 5 minutes"
        increase.toolTip = "Add 5 minutes"

        let row = NSStackView(views: [decrease, field, increase, set])
        row.alignment = .centerY
        row.spacing = 5
        field.widthAnchor.constraint(equalToConstant: 92).isActive = true

        error.textColor = .secondaryLabelColor
        error.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let content = NSStackView(views: [row, error])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 4
        content.edgeInsets = NSEdgeInsets(top: 9, left: 9, bottom: 9, right: 9)
        view = content
    }

    func prepare(text: String, defaultDuration: TimeInterval?, maximum: TimeInterval, error message: String?) {
        loadViewIfNeeded()
        field.stringValue = text
        setLimits(defaultDuration: defaultDuration, maximum: maximum)
        error.isHidden = message == nil
        error.toolTip = message
    }

    func setLimits(defaultDuration: TimeInterval?, maximum: TimeInterval) {
        self.defaultDuration = defaultDuration
        self.maximum = max(SessionMath.minimumDuration, maximum)
        field.placeholderString = defaultDuration.map(TimerDurationEntry.label) ?? "e.g. 30m"
        set.setAccessibilityLabel(defaultDuration == nil ? "Extend timer" : "Start timer")
        updateButtons()
    }

    func focus() {
        view.window?.makeKey()
        field.selectText(nil)
    }

    private func configure(_ button: NSButton, action: Selector, label: String) {
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.target = self
        button.action = action
        button.setAccessibilityLabel(label)
    }

    private var duration: TimeInterval? {
        TimerDurationEntry.duration(text: text, defaultDuration: defaultDuration, maximum: maximum)
    }

    private func updateButtons() {
        set.isEnabled = duration != nil
        decrease.isEnabled = duration.map { $0 > SessionMath.minimumDuration } ?? false
        increase.isEnabled = duration.map { $0 < maximum } ?? TimerDurationEntry.isBlank(text)
    }

    @objc private func stepDown() { step(by: -300) }
    @objc private func stepUp() { step(by: 300) }

    private func step(by change: TimeInterval) {
        let minimum = SessionMath.minimumDuration
        let upperMinute = max(minimum, (maximum / 60).rounded(.down) * 60)
        let next = SessionMath.clamp((duration ?? 0) + change, maxDuration: upperMinute)
        field.stringValue = TimerDurationEntry.label(next)
        updateButtons()
    }

    @objc private func apply() {
        guard let duration else { return }
        onSet?(duration)
    }

    func controlTextDidChange(_ notification: Notification) {
        updateButtons()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)):
            if set.isEnabled { apply() } else { NSSound.beep() }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            onCancel?()
            return true
        default:
            return false
        }
    }
}

enum TimerDurationEntry {
    static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func duration(text: String, defaultDuration: TimeInterval?, maximum: TimeInterval) -> TimeInterval? {
        let entered = isBlank(text) ? defaultDuration : DurationParser.seconds(from: text)
        guard let entered, entered.isFinite, entered >= SessionMath.minimumDuration, entered <= maximum else { return nil }
        return entered
    }

    /// Unlike the countdown, the editor needs every non-zero unit for round trips.
    static func label(_ duration: TimeInterval) -> String {
        let minutes = Int(duration / 60)
        let parts = [(minutes / 1440, "d"), (minutes / 60 % 24, "h"), (minutes % 60, "m")]
        return parts.filter { $0.0 > 0 }.map { "\($0.0)\($0.1)" }.joined(separator: " ")
    }
}
