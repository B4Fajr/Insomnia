import SwiftUI

/// The status button owns input. Its hosted view only draws the controls.
struct StatusRootView: View {
    let model: MenuBarModel
    let manager: SessionManager
    let onWidthChange: (CGFloat) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            EyeMarkView(isRunning: manager.isActive || model.starting, reduceMotion: reduceMotion)
                .frame(width: 20, height: 20)
                .phaseAnimator([CGFloat(1), reduceMotion ? 1 : 0.86, 1], trigger: model.iconBounce) { content, scale in
                    content.scaleEffect(scale)
                } animation: { _ in
                    Motion.snappy(reduceMotion: reduceMotion)
                }

            if manager.isActive || model.starting {
                Text(countdownText)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Motion.tick(reduceMotion: reduceMotion), value: countdownText)
                    .fixedSize()
            }

            HStack(spacing: 0) {
                quickAction("plus")
                    .opacity(model.starting ? 0.45 : 1)
                if manager.isActive {
                    quickAction("xmark")
                        .overlay {
                            Circle()
                                .trim(from: 0, to: model.endProgress)
                                .stroke(.primary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: 16, height: 16)
                        }
                }
            }
        }
        .padding(.horizontal, StatusQuickAction.inset)
        .frame(height: NSStatusBar.system.thickness)
        .fixedSize()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { onWidthChange($0) }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }

    private var countdownText: String {
        model.pendingCountdown ?? (manager.countdownText.isEmpty ? "Starting…" : manager.countdownText)
    }

    private func quickAction(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 9, weight: .semibold))
            .frame(width: StatusQuickAction.targetWidth, height: 20)
    }
}

enum StatusQuickAction: Equatable {
    case editor
    case addHour
    case holdToEnd

    static let inset: CGFloat = 6
    static let targetWidth: CGFloat = 20

    static func at(x: CGFloat, width: CGFloat, sessionActive: Bool) -> Self {
        // The small right margin belongs to the outermost action.
        let fromRight = width - x
        if sessionActive && fromRight <= inset + targetWidth { return .holdToEnd }
        return fromRight <= inset + targetWidth * (sessionActive ? 2 : 1) ? .addHour : .editor
    }

    static let holdDuration: TimeInterval = 0.45

    static func progress(elapsed: TimeInterval) -> CGFloat {
        min(max(elapsed / holdDuration, 0), 1)
    }
}
