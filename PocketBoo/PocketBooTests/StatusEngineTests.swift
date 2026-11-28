import XCTest
@testable import PocketBoo

final class StatusResolverTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var resolver: StatusResolver { StatusResolver(now: now) }

    private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    func testNoEvidenceIsUnknownNotAwake() {
        let r = resolver.resolve(WearableObservations(fetchedAt: now))
        XCTAssertEqual(r.status, .unknown)
        XCTAssertNil(r.observedAt)
    }

    func testActiveSleepIsSleeping() {
        var obs = WearableObservations(fetchedAt: now)
        obs.sleeps = [.init(start: ago(120), end: nil)]
        XCTAssertEqual(resolver.resolve(obs).status, .sleeping)
    }

    func testRecentWakeIsAwake() {
        var obs = WearableObservations(fetchedAt: now)
        obs.sleeps = [.init(start: ago(540), end: ago(30))]
        XCTAssertEqual(resolver.resolve(obs).status, .awake)
    }

    func testOldWakeIsUnknown() {
        var obs = WearableObservations(fetchedAt: now)
        obs.sleeps = [.init(start: ago(20 * 60), end: ago(10 * 60))]
        XCTAssertEqual(resolver.resolve(obs).status, .unknown)
    }

    func testActiveWorkoutBeatsAwake() {
        var obs = WearableObservations(fetchedAt: now)
        obs.sleeps = [.init(start: ago(540), end: ago(60))]
        obs.workouts = [.init(start: ago(15), end: nil)]
        XCTAssertEqual(resolver.resolve(obs).status, .exercising)
    }

    func testStaleOpenWorkoutIgnored() {
        var obs = WearableObservations(fetchedAt: now)
        obs.workouts = [.init(start: ago(6 * 60), end: nil)]
        XCTAssertNotEqual(resolver.resolve(obs).status, .exercising)
    }

    func testStressNeverOverridesSleep() {
        var obs = WearableObservations(fetchedAt: now)
        obs.sleeps = [.init(start: ago(60), end: nil)]
        obs.stress = .init(level: .high, measuredAt: ago(5))
        XCTAssertEqual(resolver.resolve(obs).status, .sleeping)
    }

    func testStressNeverOverridesWorkout() {
        var obs = WearableObservations(fetchedAt: now)
        obs.workouts = [.init(start: ago(10), end: nil)]
        obs.stress = .init(level: .high, measuredAt: ago(5))
        XCTAssertEqual(resolver.resolve(obs).status, .exercising)
    }

    func testStressAloneIsLowConfidence() {
        var obs = WearableObservations(fetchedAt: now)
        obs.stress = .init(level: .high, measuredAt: ago(30))
        let r = resolver.resolve(obs)
        XCTAssertEqual(r.status, .stressed)
        XCTAssertLessThan(r.confidence ?? 1, 0.5)
    }

    func testLowRecoveryIsRecovering() {
        var obs = WearableObservations(fetchedAt: now)
        obs.recovery = .init(score: 20, lowThreshold: 34, measuredAt: ago(120))
        XCTAssertEqual(resolver.resolve(obs).status, .recovering)
    }

    func testYesterdaysRecoveryIgnored() {
        var obs = WearableObservations(fetchedAt: now)
        obs.recovery = .init(score: 20, lowThreshold: 34, measuredAt: ago(30 * 60))
        XCTAssertEqual(resolver.resolve(obs).status, .unknown)
    }

    func testSleepHeartRateContext() {
        var obs = WearableObservations(fetchedAt: now)
        obs.latestHeartRate = .init(timestamp: ago(10), context: .sleep)
        XCTAssertEqual(resolver.resolve(obs).status, .sleeping)
        obs.latestHeartRate = .init(timestamp: ago(90), context: .sleep)
        XCTAssertEqual(resolver.resolve(obs).status, .unknown)
    }

    func testMockProviderRoundTripsEveryStatus() {
        for status in PartnerStatus.allCases {
            let obs = MockWearableProvider.observations(for: status, now: now)
            XCTAssertEqual(resolver.resolve(obs).status, status, "mock for \(status)")
        }
    }
}

final class FreshnessTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testBuckets() {
        XCTAssertEqual(StatusFreshness.of(updatedAt: now.addingTimeInterval(-60), now: now), .fresh)
        XCTAssertEqual(StatusFreshness.of(updatedAt: now.addingTimeInterval(-30 * 60), now: now), .aging)
        XCTAssertEqual(StatusFreshness.of(updatedAt: now.addingTimeInterval(-3 * 3600), now: now), .stale)
        XCTAssertEqual(StatusFreshness.of(updatedAt: now.addingTimeInterval(-13 * 3600), now: now), .unavailable)
        XCTAssertEqual(StatusFreshness.of(updatedAt: nil, now: now), .unavailable)
    }

    func testStaleDataIsNeverPresentedAsCurrent() {
        let snap = PartnerStatusSnapshot(status: .sleeping, observedAt: now.addingTimeInterval(-4 * 3600),
                                         updatedAt: now.addingTimeInterval(-3 * 3600))
        let p = StatusPresentation(snapshot: snap, now: now)
        XCTAssertEqual(p.availability, .stale)
        XCTAssertTrue(p.headline.contains("was"), p.headline)
        XCTAssertEqual(p.themePose, .unknown)
    }

    func testVeryOldDataBecomesUnknown() {
        let snap = PartnerStatusSnapshot(status: .exercising, observedAt: now.addingTimeInterval(-20 * 3600),
                                         updatedAt: now.addingTimeInterval(-20 * 3600))
        let p = StatusPresentation(snapshot: snap, now: now)
        XCTAssertEqual(p.pose, .unknown)
        XCTAssertEqual(p.availability, .unavailable)
    }

    func testPausedSharingHidesStatus() {
        let snap = PartnerStatusSnapshot(status: .sleeping, observedAt: now, updatedAt: now)
        let p = StatusPresentation(snapshot: snap, sharingPaused: true, now: now)
        XCTAssertEqual(p.availability, .paused)
        XCTAssertNotEqual(p.pose, .sleeping)
    }

    func testTransitionDatesAreInTheFuture() {
        let updated = now.addingTimeInterval(-20 * 60)
        let dates = StatusFreshness.transitionDates(updatedAt: updated, after: now)
        XCTAssertEqual(dates.count, 2) // aging→stale, stale→unavailable
        XCTAssertTrue(dates.allSatisfy { $0 > now })
    }
}

final class SpriteDataTests: XCTestCase {
    func testEverySpeciesHasEveryPose() {
        for species in CreatureSpecies.allCases {
            for pose in CreaturePose.allCases {
                let rows = SpriteData.frames["\(species.rawValue)_\(pose.rawValue)"]
                XCTAssertNotNil(rows, "\(species)_\(pose)")
                XCTAssertEqual(rows?.count, SpriteData.size)
                XCTAssertTrue(rows?.allSatisfy { $0.count == SpriteData.size } ?? false)
            }
        }
    }

    func testEveryPaletteCharIsDefined() {
        for color in CreatureColor.allCases {
            for species in CreatureSpecies.allCases {
                let palette = SpriteRenderer.palette(species: species, color: color)
                for (key, rows) in SpriteData.frames where key.hasPrefix(species.rawValue + "_") {
                    for ch in Set(rows.joined()) where ch != "." {
                        XCTAssertNotNil(palette[ch], "\(key) uses undefined palette char \(ch)")
                    }
                }
            }
        }
    }

    func testRendererProducesImages() {
        let image = SpriteRenderer.shared.creatureImage(CreatureIdentity(species: .boo), pose: .sleeping)
        XCTAssertEqual(image?.width, 32)
        XCTAssertNotNil(SpriteRenderer.shared.decorationImage("heart"))
    }
}

final class BackendCodingTests: XCTestCase {
    func testParsesPostgresMicroseconds() {
        XCTAssertNotNil(BackendCoding.parseTimestamp("2026-11-28T09:12:03.123456+00:00"))
        XCTAssertNotNil(BackendCoding.parseTimestamp("2026-11-28T09:12:03+00:00"))
        XCTAssertNotNil(BackendCoding.parseTimestamp("2026-11-28T09:12:03.5Z"))
    }

    func testDecodesDashboard() throws {
        let json = """
        {
          "me": {"id": "11111111-1111-1111-1111-111111111111", "display_name": "Lee", "character_id": "bun",
                 "character_name": "Bunny", "character_color": "rose"},
          "sharing": {"sharing_enabled": true, "share_sleep": true, "share_activity": true,
                      "share_recovery": false, "share_stress": false},
          "my_status": null,
          "wearables": [{"provider": "oura", "status": "connected", "last_synced_at": "2026-11-28T09:12:03.123456+00:00", "last_error": null}],
          "relationship": {"id": "33333333-3333-3333-3333-333333333333", "status": "active", "invite_code": null, "is_inviter": false},
          "partner": {"id": "22222222-2222-2222-2222-222222222222", "display_name": "Sam", "character_id": "boo",
                      "character_name": "Spooky", "character_color": "lilac", "sharing_enabled": true,
                      "status": {"user_id": "22222222-2222-2222-2222-222222222222", "status": "sleeping", "confidence": 0.9,
                                 "source": "whoop", "observed_at": "2026-11-28T03:00:00+00:00",
                                 "updated_at": "2026-11-28T09:10:00.5+00:00"}},
          "unread_interactions": [{"id": "44444444-4444-4444-4444-444444444444", "interaction_type": "hug",
                                   "created_at": "2026-11-28T09:00:00+00:00"}]
        }
        """
        let dto = try BackendCoding.decoder.decode(DashboardDTO.self, from: Data(json.utf8))
        let state = dto.toRemoteState()
        XCTAssertEqual(state.pairing.partner?.displayName, "Sam")
        XCTAssertEqual(state.pairing.partner?.creature.species, .boo)
        XCTAssertEqual(state.pairing.partner?.status?.status, .sleeping)
        XCTAssertEqual(state.pairing.partner?.status?.source, .whoop)
        XCTAssertEqual(state.wearables.first?.provider, .oura)
        XCTAssertEqual(state.unreadInteractions.count, 1)
    }
}
