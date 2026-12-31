import Foundation

// Deterministic queues: expose the gap between reading a message and publishing it on main.
final class DispatchQueue {
    static let main = DispatchQueue()
    private var work: [() -> Void] = []
    func async(execute: @escaping () -> Void) { work.append(execute) }
    func drain() { while !work.isEmpty { work.removeFirst()() } }
}

final class NWConnection {
    enum State { case ready, failed(String), cancelled }
    var state = State.ready
    func cancel() { state = .cancelled }
}

final class StreamClient {
    let queue = DispatchQueue()
    var connection: NWConnection? = NWConnection()
    var connected = false
    var goodbye: String?
    var pending: String?
    var pinRefused = false
    var ends: [String] = []
    func takePendingGoodbye(from c: NWConnection) -> String? {
        defer { pending = nil }
        return pending
    }
    func connectionLost(_ c: NWConnection, error: String? = nil) {
        ends.append(goodbye ?? error ?? "closed")
    }
    func finishPendingPinRefusal(from c: NWConnection) -> Bool {
        guard c === connection, pinRefused else { return false }
        pinRefused = false
        ends.append("pin-refused")
        return true
    }

    // DEADLINE
}

struct HomeAttempts {
    var rowDials = 7
    var lastRowDialAt: Double? = 60
    var rowUnresponsive = true

    // RESET
}

var attempts = HomeAttempts()
attempts.restartHomeAttempts()
precondition(attempts.rowDials == 0 && attempts.lastRowDialAt == nil && !attempts.rowUnresponsive,
             "a returning window retries the same home row")

func simulate(state: NWConnection.State = .ready, pending: String? = nil, published: String? = nil,
              pinRefused: Bool = false, replaced: Bool = false) -> [String] {
    let client = StreamClient()
    let c = client.connection!
    c.state = state
    client.goodbye = published
    client.resolveHomeDialDeadline(c) { $0.ends.append("fallback") }
    client.queue.drain() // network turn is over but the main deadline has not yet run
    client.pending = pending
    client.pinRefused = pinRefused
    if replaced { client.connection = NWConnection() }
    DispatchQueue.main.drain()
    return client.ends
}

precondition(simulate(pending: "removed") == ["removed"], "decoded goodbye wins before publication")
precondition(simulate(published: "busy") == ["busy"], "published goodbye wins")
precondition(simulate(pinRefused: true) == ["pin-refused"], "late pin refusal wins before fallback")
precondition(simulate(pinRefused: true, replaced: true).isEmpty, "old pin refusal does not affect the replacement")
precondition(simulate(state: .failed("tls")) == ["tls"], "terminal TLS error goes through the normal end")
precondition(simulate(replaced: true).isEmpty, "a stale deadline cannot act on the replacement")
precondition(simulate() == ["fallback"], "silence still reaches the fallback decision")
print("home-transitions: 8 transition checks passed")
