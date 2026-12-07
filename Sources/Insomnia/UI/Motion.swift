import AppKit
import SwiftUI

/// Timing and curves for the status icon and countdown.
@MainActor
enum Motion {
    static let baseResponse: TimeInterval = 0.35
    static let baseDampingFraction = 0.72
    /// Baseline spring used to compare the icon and countdown curves.
    static let base: Animation = .spring(response: baseResponse, dampingFraction: baseDampingFraction)
    /// Icon tap feedback, with a slight overshoot.
    static let snappy: Animation = .spring(response: 0.25, dampingFraction: 0.6)
    /// Curves for the countdown's numeric transitions.
    static let tick: Animation = .spring(response: 0.18, dampingFraction: 0.85)
    /// Reduce Motion replacement for the springs.
    static let reduced: Animation = .easeInOut(duration: 0.15)

    /// The eye's blink. The lid and the pupil run on their own curves, and
    /// each direction has its own, so the lid is seen lifting and the pupil
    /// is seen arriving: long enough to read as a blink, not a flicker.
    /// Opening: the lid lifts on a slow spring.
    static let blinkResponse: TimeInterval = 0.95
    static let blinkDampingFraction = 0.9
    static let blink: Animation = .spring(response: blinkResponse, dampingFraction: blinkDampingFraction)
    /// Closing: the lid drops a little quicker and nearer critical damping.
    static let blinkCloseResponse: TimeInterval = 0.8
    static let blinkCloseDampingFraction = 0.95
    static let blinkClose: Animation = .spring(response: blinkCloseResponse, dampingFraction: blinkCloseDampingFraction)
    /// Reduce Motion: the lid and the lashes crossfade instead.
    static let reducedBlinkDuration: TimeInterval = 0.3
    static let reducedBlink: Animation = .easeInOut(duration: reducedBlinkDuration)

    /// The pupil arriving behind the lifting lid: a bouncier spring (peak
    /// scale about 1.04) that starts once the lid is under way. Keyed on
    /// the eye state, so a close during the delay retargets it rather than
    /// letting it run late.
    static let pupilOpenResponse: TimeInterval = 0.5
    static let pupilOpenDampingFraction = 0.6
    static let pupilOpenDelay: TimeInterval = 0.2
    static let pupilOpen: Animation = .spring(response: pupilOpenResponse, dampingFraction: pupilOpenDampingFraction).delay(pupilOpenDelay)
    /// The pupil shrinking away as the lid drops: no delay, no bounce.
    static let pupilCloseDuration: TimeInterval = 0.4
    static let pupilClose: Animation = .easeOut(duration: pupilCloseDuration)
    /// The pupil's scale in the closed eye; 1 in the open eye and, since it
    /// never scales, under Reduce Motion.
    static let pupilClosedScale: CGFloat = 0.6

    /// The lid's blink in one direction; a crossfade under Reduce Motion.
    static func blink(opening: Bool, reduceMotion: Bool = Motion.reduceMotion) -> Animation {
        if reduceMotion { return reducedBlink }
        return opening ? blink : blinkClose
    }

    /// The pupil's blink in one direction. Under Reduce Motion it does not
    /// scale at all: only its opacity moves, on the same crossfade as the lid.
    static func pupil(opening: Bool, reduceMotion: Bool = Motion.reduceMotion) -> Animation {
        if reduceMotion { return reducedBlink }
        return opening ? pupilOpen : pupilClose
    }

    /// System Reduce Motion setting, read live so toggling it in System
    /// Settings takes effect on the next animation.
    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    static func snappy(reduceMotion: Bool = Motion.reduceMotion) -> Animation {
        reduceMotion ? reduced : snappy
    }

    static func tick(reduceMotion: Bool = Motion.reduceMotion) -> Animation {
        reduceMotion ? reduced : tick
    }
}
