import Foundation
import WatchConnectivity
import WatchKit

/// Mirror of the workout running on the iPhone. The phone is the source of
/// truth: the watch only displays its state and sends "set done" events back.
struct WatchWorkout: Equatable {
    var workoutId: String
    var session: String
    var unit: String
    var done: Int
    var total: Int
    var restEndsAt: Date?
    var exerciseId: String?
    var exerciseName: String?
    var setId: String?
    var setNumber: Int
    var totalSets: Int
    var isWarmup: Bool
    var previousWeight: Double?
    var previousReps: Int?
    var suggestedWeight: Double?
    var repsMin: Int?

    init?(_ context: [String: Any]) {
        guard context["active"] as? Bool == true,
              let workoutId = context["workoutId"] as? String else { return nil }
        self.workoutId = workoutId
        session = context["session"] as? String ?? "Workout"
        unit = context["unit"] as? String ?? "kg"
        done = (context["done"] as? NSNumber)?.intValue ?? 0
        total = (context["total"] as? NSNumber)?.intValue ?? 0
        if let rest = (context["restEndsAt"] as? NSNumber)?.doubleValue, rest > 0 {
            restEndsAt = Date(timeIntervalSince1970: rest)
        }
        let exercise = context["exercise"] as? [String: Any]
        exerciseId = exercise?["id"] as? String
        exerciseName = exercise?["name"] as? String
        setId = exercise?["setId"] as? String
        setNumber = (exercise?["setNumber"] as? NSNumber)?.intValue ?? 0
        totalSets = (exercise?["totalSets"] as? NSNumber)?.intValue ?? 0
        isWarmup = exercise?["isWarmup"] as? Bool ?? false
        previousWeight = (exercise?["previousWeight"] as? NSNumber)?.doubleValue
        previousReps = (exercise?["previousReps"] as? NSNumber)?.intValue
        suggestedWeight = (exercise?["suggestedWeight"] as? NSNumber)?.doubleValue
        repsMin = (exercise?["repsMin"] as? NSNumber)?.intValue
    }
}

final class WorkoutModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var workout: WatchWorkout?
    @Published private(set) var phoneReachable = false
    @Published var pendingSetId: String?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func completeSet(weight: Double, reps: Int) {
        guard let workout, let setId = workout.setId, let exerciseId = workout.exerciseId else { return }
        let message: [String: Any] = [
            "type": "completeSet",
            "workoutId": workout.workoutId,
            "exerciseId": exerciseId,
            "setId": setId,
            "weight": weight,
            "reps": reps,
        ]
        pendingSetId = setId
        send(message)
        WKInterfaceDevice.current().play(.success)
    }

    func skipRest() {
        guard let workout else { return }
        restFinished()
        send(["type": "skipRest", "workoutId": workout.workoutId])
    }

    /// The countdown ended on the watch: show the next set without waiting for the phone.
    func restFinished() {
        workout?.restEndsAt = nil
    }

    private func send(_ message: [String: Any]) {
        let session = WCSession.default
        if session.activationState == .activated && session.isReachable {
            session.sendMessage(message, replyHandler: nil) { _ in
                // Queued delivery survives the phone app being in the background.
                session.transferUserInfo(message)
            }
        } else {
            session.transferUserInfo(message)
        }
    }

    private func apply(_ context: [String: Any]) {
        DispatchQueue.main.async {
            let next = WatchWorkout(context)
            if next?.setId != self.pendingSetId { self.pendingSetId = nil }
            self.workout = next
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        apply(session.receivedApplicationContext)
        DispatchQueue.main.async { self.phoneReachable = session.isReachable }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        apply(applicationContext)
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.phoneReachable = session.isReachable }
    }
}
