import Foundation
import SwiftData
import os

/// Goes through saved videos after a session, one shot at a time, newest session first.
/// Never while recording: it would take time from shot detection and heat the phone.
@MainActor
enum FormReader {
    /// What decides whether to read. A change cancels the current run and starts another.
    struct Work: Equatable {
        let hand: ShootingHand?
        let allowed: Bool  // app in front, and not recording
        let sessions: Int
    }

    private static let log = Logger(subsystem: "ShotTracker", category: "form")

    static func pending(_ session: SessionRecord, hand: ShootingHand) -> [ShotRecord] {
        guard session.videoFile != nil else { return [] }
        return session.shots.filter { $0.formHand != hand.rawValue }.sorted { $0.releaseTime < $1.releaseTime }
    }

    static func run(_ work: Work, in context: ModelContext) async {
        guard work.allowed, let hand = work.hand else { return }
        let newest = FetchDescriptor<SessionRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        for session in (try? context.fetch(newest)) ?? [] {
            guard session.modelContext != nil, let video = session.videoFile,
                  let calibration = try? JSONDecoder().decode(Calibration.self, from: session.calibration),
                  let toImage = calibration.toCourt?.inverse else { continue }
            for shot in pending(session, hand: hand) {
                while ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
                    try? await Task.sleep(for: .seconds(30))
                    if Task.isCancelled { return }
                }
                guard shot.modelContext != nil else { break }  // deleted meanwhile
                var reading = FormVideo.Reading()
                if let x = shot.courtX, let y = shot.courtY, let feet = toImage.project(CGPoint(x: x, y: y)) {
                    do {
                        reading = try await FormVideo.read(SessionFiles.folder.appending(path: video),
                                                           release: shot.releaseTime, feet: feet, hand: hand.rawValue)
                    } catch {
                        if Task.isCancelled { return }
                        // Left unread, so the next launch tries again.
                        log.notice("Could not read a shot: \(String(describing: error), privacy: .public)")
                        break
                    }
                }
                guard !Task.isCancelled else { return }
                guard shot.modelContext != nil else { break }
                (shot.kneeBend, shot.kneeGap) = (reading.knee?.value, reading.knee?.gap)
                (shot.elbowBend, shot.elbowGap) = (reading.elbow?.value, reading.elbow?.gap)
                shot.formHand = hand.rawValue
                try? context.save()
            }
        }
    }
}
