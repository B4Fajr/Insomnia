import Foundation
import Observation

@MainActor
@Observable
final class MenuBarModel {
    var starting = false
    var pendingCountdown: String?
    var iconBounce = 0
    var endProgress: CGFloat = 0
}
