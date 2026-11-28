import Foundation

/// Tunable thresholds for the status engine. Mirrored in
/// supabase/functions/_shared/status-engine.ts — keep them in sync.
enum StatusRules {
    /// A sleep that ended this recently is evidence the person is awake.
    static let wakeWindow: TimeInterval = 4 * 3600
    /// Heart-rate samples older than this aren't "current".
    static let heartRateWindow: TimeInterval = 30 * 60
    /// Workout HR samples must be very recent to mean "exercising now".
    static let workoutHeartRateWindow: TimeInterval = 15 * 60
    /// An open workout older than this is treated as a stuck/abandoned session.
    static let maxOpenWorkout: TimeInterval = 4 * 3600
    /// Grace period after a workout ends where we still show exercising.
    static let workoutCooldown: TimeInterval = 10 * 60
    /// A finished workout this recent is weak evidence of being awake.
    static let postWorkoutAwakeWindow: TimeInterval = 2 * 3600
    /// Recovery/readiness scores are daily; ignore yesterday's.
    static let recoveryWindow: TimeInterval = 18 * 3600
    /// Daily stress summaries are only relevant today.
    static let stressWindow: TimeInterval = 12 * 3600
}

/// Confidence levels. Deliberately coarse: wearables can't tell us much.
enum StatusConfidence {
    static let confirmedSession = 0.9
    static let heartRateContext = 0.7
    static let recentWake = 0.75
    static let recentWorkoutEnd = 0.6
    static let lowRecovery = 0.55
    static let stressInference = 0.35
}
