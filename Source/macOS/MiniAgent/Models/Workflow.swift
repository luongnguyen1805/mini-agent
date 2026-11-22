import Foundation

struct Workflow: Identifiable, Hashable {
    let id: String
    let name: String
    let summary: String
    let steps: [String]
}

enum StepStatus: Hashable {
    case pending
    case running
    case completed
    case failed

    var title: String {
        switch self {
        case .pending: "Pending"
        case .running: "Running"
        case .completed: "Completed"
        case .failed: "Failed"
        }
    }
}

enum RunState: Hashable {
    case idle
    case running
    case completed
    case failed

    var title: String {
        switch self {
        case .idle: "Not Run"
        case .running: "Running"
        case .completed: "Completed"
        case .failed: "Failed"
        }
    }
}

/// Status of one workflow run: one status per workflow step.
struct WorkflowRun: Hashable {
    var statuses: [StepStatus]
    /// Why the run failed, shown to the user.
    var message: String?
    /// When Run was clicked; nil for a run that never started.
    var startedAt: Date?

    init(stepCount: Int) {
        statuses = Array(repeating: .pending, count: stepCount)
    }

    init(statuses: [StepStatus]) {
        self.statuses = statuses
    }

    func status(at index: Int) -> StepStatus {
        statuses.indices.contains(index) ? statuses[index] : .pending
    }

    var state: RunState {
        if statuses.contains(.failed) { return .failed }
        if statuses.contains(.running) { return .running }
        if !statuses.isEmpty && statuses.allSatisfy({ $0 == .completed }) { return .completed }
        return .idle
    }

    var completedCount: Int {
        statuses.filter { $0 == .completed }.count
    }

    /// Completes `index` and starts the next step.
    mutating func advance(past index: Int) {
        guard statuses.indices.contains(index) else { return }
        statuses[index] = .completed
        if statuses.indices.contains(index + 1) {
            statuses[index + 1] = .running
        }
    }

    /// Fails the running step.
    mutating func fail(_ message: String) {
        statuses = statuses.map { $0 == .running ? .failed : $0 }
        self.message = message
    }
}
