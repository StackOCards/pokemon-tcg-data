import Foundation

/// Resolves normalized observations into a single `PartnerStatus`.
///
/// Rules of thumb:
///  * Collect every status the evidence supports, then pick by priority
///    (sleeping > exercising > awake > recovering > stressed).
///  * Absence of evidence is `unknown` — never assume "awake" just because
///    there's no sleep record.
///  * Stress is a weak physiological inference and can never override a
///    confirmed sleep or workout.
struct StatusResolver {
    struct Resolution: Equatable {
        var status: PartnerStatus
        var confidence: Double?
        var observedAt: Date?
        var reason: String
    }

    var now: Date

    func resolve(_ obs: WearableObservations) -> Resolution {
        var candidates: [Resolution] = []

        // Sleeping ---------------------------------------------------------
        if let active = obs.sleeps.first(where: { isActive($0) }) {
            candidates.append(.init(status: .sleeping, confidence: StatusConfidence.confirmedSession,
                                    observedAt: active.start, reason: "sleep session in progress"))
        } else if let hr = obs.latestHeartRate, hr.context == .sleep, age(hr.timestamp) <= StatusRules.heartRateWindow {
            candidates.append(.init(status: .sleeping, confidence: StatusConfidence.heartRateContext,
                                    observedAt: hr.timestamp, reason: "recent heart rate tagged as sleep"))
        }

        // Exercising -------------------------------------------------------
        if let active = obs.workouts.first(where: { isActive($0) && age($0.start) <= StatusRules.maxOpenWorkout }) {
            candidates.append(.init(status: .exercising, confidence: StatusConfidence.confirmedSession,
                                    observedAt: active.start, reason: "workout in progress"))
        } else if let hr = obs.latestHeartRate, hr.context == .workout, age(hr.timestamp) <= StatusRules.workoutHeartRateWindow {
            candidates.append(.init(status: .exercising, confidence: StatusConfidence.heartRateContext,
                                    observedAt: hr.timestamp, reason: "recent heart rate tagged as workout"))
        } else if let ended = latestEnd(obs.workouts), age(ended) <= StatusRules.workoutCooldown {
            candidates.append(.init(status: .exercising, confidence: StatusConfidence.recentWorkoutEnd,
                                    observedAt: ended, reason: "workout just finished"))
        }

        // Awake ------------------------------------------------------------
        let lastWake = latestEnd(obs.sleeps)
        if let wake = lastWake, age(wake) <= StatusRules.wakeWindow, !obs.sleeps.contains(where: isActive) {
            candidates.append(.init(status: .awake, confidence: StatusConfidence.recentWake,
                                    observedAt: wake, reason: "woke up recently"))
        } else if let hr = obs.latestHeartRate, [.awake, .live, .rest].contains(hr.context), age(hr.timestamp) <= StatusRules.heartRateWindow {
            candidates.append(.init(status: .awake, confidence: StatusConfidence.heartRateContext,
                                    observedAt: hr.timestamp, reason: "recent awake heart rate"))
        } else if let ended = latestEnd(obs.workouts), age(ended) <= StatusRules.postWorkoutAwakeWindow {
            candidates.append(.init(status: .awake, confidence: StatusConfidence.recentWorkoutEnd,
                                    observedAt: ended, reason: "finished a workout recently"))
        }

        // Recovering -------------------------------------------------------
        if let r = obs.recovery, age(r.measuredAt) <= StatusRules.recoveryWindow, r.score < r.lowThreshold {
            candidates.append(.init(status: .recovering, confidence: StatusConfidence.lowRecovery,
                                    observedAt: r.measuredAt, reason: "low recovery score"))
        }

        // Stressed (weakest) -----------------------------------------------
        if let s = obs.stress, s.level == .high, age(s.measuredAt) <= StatusRules.stressWindow {
            candidates.append(.init(status: .stressed, confidence: StatusConfidence.stressInference,
                                    observedAt: s.measuredAt, reason: "high stress summary"))
        }

        return candidates.min(by: { $0.status.priority < $1.status.priority })
            ?? .init(status: .unknown, confidence: nil, observedAt: nil, reason: "insufficient evidence")
    }

    private func isActive(_ s: WearableObservations.Session) -> Bool {
        s.start <= now && (s.end == nil || s.end! > now)
    }

    private func latestEnd(_ sessions: [WearableObservations.Session]) -> Date? {
        sessions.compactMap(\.end).filter { $0 <= now }.max()
    }

    private func age(_ date: Date) -> TimeInterval { now.timeIntervalSince(date) }
}
