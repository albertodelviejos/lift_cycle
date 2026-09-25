import SwiftUI
import WatchKit

struct ContentView: View {
    @EnvironmentObject private var model: WorkoutModel

    var body: some View {
        if let workout = model.workout {
            if let end = workout.restEndsAt, end > Date() {
                RestView(workout: workout, endsAt: end)
            } else if workout.setId != nil {
                SetView(workout: workout)
                    .id(workout.setId)
            } else {
                FinishedView(workout: workout)
            }
        } else {
            IdleView()
        }
    }
}

private struct IdleView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.system(size: 36))
                .foregroundStyle(.tint)
            Text("Lift Cycle").font(.headline)
            Text("Empieza un entreno en el iPhone y lo verás aquí.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

private func format(_ value: Double) -> String {
    value.truncatingRemainder(dividingBy: 1) == 0
        ? String(Int(value)) : String(format: "%.1f", value)
}

private struct SetView: View {
    @EnvironmentObject private var model: WorkoutModel
    let workout: WatchWorkout
    @State private var weight: Double
    @State private var reps: Int
    @FocusState private var focus: Field?
    private enum Field { case weight, reps }

    init(workout: WatchWorkout) {
        self.workout = workout
        _weight = State(initialValue: workout.suggestedWeight ?? workout.previousWeight ?? 0)
        _reps = State(initialValue: workout.previousReps ?? workout.repsMin ?? 8)
    }

    private var step: Double { workout.unit == "lb" ? 5 : 2.5 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(workout.exerciseName ?? "Ejercicio")
                    .font(.headline)
                    .lineLimit(2)
                Text("\(workout.isWarmup ? "Calentamiento" : "Serie") \(workout.setNumber) de \(workout.totalSets) · \(workout.done)/\(workout.total)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if let w = workout.previousWeight, let r = workout.previousReps {
                    Label("Anterior: \(format(w)) × \(r)", systemImage: "clock.arrow.circlepath")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let s = workout.suggestedWeight {
                    Label("Prueba \(format(s)) \(workout.unit)", systemImage: "arrow.up.right")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                }
                HStack {
                    valueBox(title: workout.unit, value: format(weight), field: .weight)
                    valueBox(title: "reps", value: "\(reps)", field: .reps)
                }
                .padding(.vertical, 2)
                Button {
                    model.completeSet(weight: weight, reps: reps)
                } label: {
                    Label(model.pendingSetId == workout.setId ? "Enviando…" : "Serie hecha",
                          systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .tint(.green)
                .disabled(weight <= 0 || reps <= 0 || model.pendingSetId == workout.setId)
            }
        }
        .digitalCrownRotation(
            focus == .reps ? Binding(get: { Double(reps) }, set: { reps = max(1, Int($0.rounded())) })
                           : Binding(get: { weight }, set: { weight = max(0, ($0 / step).rounded() * step) }),
            from: 0, through: focus == .reps ? 100 : 1000,
            by: focus == .reps ? 1 : step,
            sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onAppear { focus = .weight }
    }

    private func valueBox(title: String, value: String, field: Field) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.title3.monospacedDigit().bold())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8)
            .stroke(focus == field ? Color.accentColor : Color.gray.opacity(0.4), lineWidth: 2))
        .focusable(true)
        .focused($focus, equals: field)
        .onTapGesture { focus = field }
    }
}

private struct RestView: View {
    @EnvironmentObject private var model: WorkoutModel
    let workout: WatchWorkout
    let endsAt: Date
    @State private var buzzed = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(endsAt.timeIntervalSince(context.date).rounded(.up)))
            VStack(spacing: 6) {
                Text("Descanso").font(.caption).foregroundStyle(.secondary)
                Text(String(format: "%d:%02d", left / 60, left % 60))
                    .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                if let name = workout.exerciseName {
                    Text("Siguiente: \(name)").font(.caption2).lineLimit(1)
                }
                Button("Saltar") { model.skipRest() }
            }
            .onChange(of: left) { _, value in
                if value == 0 && !buzzed {
                    buzzed = true
                    WKInterfaceDevice.current().play(.notification)
                    model.restFinished()
                }
            }
        }
    }
}

private struct FinishedView: View {
    let workout: WatchWorkout
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 36)).foregroundStyle(.green)
            Text("Todas las series hechas").font(.headline).multilineTextAlignment(.center)
            Text("Termina la sesión en el iPhone.").font(.footnote).foregroundStyle(.secondary)
        }
        .padding()
    }
}
