import Foundation

var checks = 0
var failures = 0
func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    checks += 1
    if !ok { failures += 1; print("FAIL \(what())") }
}

check(AttemptLog.framesShown(total: 3, dropped: 3) == 0, "an all-dropped sample is not a first picture")
check(AttemptLog.framesShown(total: 3, dropped: 2) == 1, "count only the renderer's displayed frames")
check(AttemptLog.framesShown(total: 1, dropped: 3) == 0, "inconsistent snapshots do not claim displayed frames")

let id = "123e4567-e89b-12d3-a456-426614174000"
let upper = "123E4567-E89B-12D3-A456-426614174000"

// UUID validation
check(AttemptLog.validID(id) == id, "a canonical UUID is kept lower case")
check(AttemptLog.validID(upper) == id, "an upper-case UUID is canonicalised")
let badIDs: [String?] = [nil, "", "not-a-uuid", String(id.dropLast()), id + "0", "{" + id + "}", id + "\n", " " + id, id.replacingOccurrences(of: "-", with: ""), id.replacingOccurrences(of: "1", with: "g")]
for bad in badIDs {
    check(AttemptLog.validID(bad) == nil, "not a canonical UUID: \(bad ?? "nil")")
}

// Tokens: only lower-case letters, digits, hyphen, underscore; 1...40 bytes
check(AttemptLog.token("posix-54") == "posix-54", "a hyphen token is safe")
check(AttemptLog.token("image_stall") == "image_stall", "an underscore token is safe")
check(AttemptLog.token("") == nil, "an empty token is refused")
check(AttemptLog.token(String(repeating: "a", count: 41)) == nil, "a token past 40 bytes is refused")
for bad in ["192.168.1.1", "Kitchen iPad", "home\nAttempt x", "Wi-Fi", "UP"] {
    check(AttemptLog.token(bad) == nil, "private text or another alphabet is refused: \(bad)")
}

// A record: milestones, once, one closure
var host = AttemptLog(id: upper, side: .host)!
check(host.id == id, "the record keeps the canonical UUID")
check(host.line(event: "hello", details: [("door", "home"), ("origin", "lan"), ("link", "wifi"), ("tls", "yes")])
      == "Attempt \(id): host hello door=home origin=lan link=wifi tls=yes", "the host hello line's exact shape")
check(host.line(event: "frame-sent", details: [("keyframe", "yes")], once: true)
      == "Attempt \(id): host frame-sent keyframe=yes", "the first frame line")
check(host.line(event: "frame-sent", details: [("keyframe", "no")], once: true) == nil, "a once milestone is said once")
check(host.line(event: "bad", details: [("ip", "127.0.0.1")]) == nil, "an unsafe detail is refused whole")
check(host.line(event: "closed", details: [("by", "device")]) == "Attempt \(id): host closed by=device", "no details beyond its own are needed")
check(host.close(by: .host, reason: "quit") == "Attempt \(id): host closed by=host reason=quit", "the host closure line")
check(host.close(by: .device, reason: "user") == nil, "only one closure line")
check(host.line(event: "hello") == nil, "no milestone after the closure")

var device = AttemptLog.make(side: .device)
check(AttemptLog.validID(device.id) == device.id, "a made attempt id is a valid UUID")
var other = AttemptLog.make(side: .device)
check(device.id != other.id, "two attempts get different UUIDs")
check(device.line(event: "dial", details: [("route", "network")]) == "Attempt \(device.id): device dial route=network", "the device dial line")
check(device.close(by: .unknown, reason: "closed") == "Attempt \(device.id): device closed by=unknown reason=closed", "unknown closure is honest")
check(AttemptLog(id: nil, side: .host) == nil && AttemptLog(id: "nope", side: .host) == nil, "no record without a valid UUID")

// Goodbye reasons as fixed tokens
let goodbyeTokens: [(String?, String)] = [
    (Goodbye.removed, "removed"), (Goodbye.remoteOff, "remote-off"), (Goodbye.internetOff, "internet-off"),
    (Goodbye.quit, "quit"), (Goodbye.busy, "busy"), (Goodbye.pairingRequired, "pairing-required"),
    (Goodbye.update, "update"), (Goodbye.restarting, "restarting"),
    ("a future reason with private text", "other"), (nil, "unreadable"), ("", "unreadable"),
]
for (reason, want) in goodbyeTokens {
    let got = AttemptLog.goodbyeReasonToken(reason)
    check(got == want && AttemptLog.token(got) == got, "goodbye reason \(reason ?? "nil") is \(want), got \(got)")
}
check(AttemptLog.networkReason(54) == "posix-54" && AttemptLog.token(AttemptLog.networkReason(54)) == "posix-54", "a POSIX code is a token")

// The Hello's additive field and an older reader
struct OldHello: Codable, Equatable {
    var appVersion: String?, build: String?, `protocol`: Int?, device: String?
}
var hello = Hello(appVersion: "1.0", build: "42", protocol: 1, device: "iPad")
hello.attempt = id
let json = String(decoding: Wire.encode(hello), as: UTF8.self)
check(json.contains("\"attempt\":\"\(id)\""), "the attempt rides in the hello")
let decoded = Wire.decode(Hello.self, from: Wire.encode(hello))
check(decoded == hello && decoded?.attempt == id, "the hello round-trips with its attempt")
check(Wire.decode(OldHello.self, from: Wire.encode(hello)) == OldHello(appVersion: "1.0", build: "42", protocol: 1, device: "iPad"),
      "an older reader skips the attempt field")
check(!String(decoding: Wire.encode(Hello()), as: UTF8.self).contains("attempt"), "an empty hello has no attempt key")
check(String(decoding: Wire.encode(Hello()), as: UTF8.self) == "{}", "an empty hello is still {}")
var bare = Hello(appVersion: "1.0")
check(Wire.decode(Hello.self, from: Wire.encode(bare))?.attempt == nil, "a hello without an attempt decodes with nil")

print(failures == 0 ? "attempt-log: \(checks) checks passed" : "attempt-log: \(failures) of \(checks) checks FAILED")
exit(failures == 0 ? 0 : 1)
