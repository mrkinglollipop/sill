# `attempt-log`

**Checks:** the privacy-safe attempt correlation line (Sources/StreamProtocol/AttemptLog.swift): UUID validation (canonical lower-case result, bad lengths, braces, spaces, newlines and non-hex refused), the token rule (only 1–40 lower-case ASCII letters, digits, hyphens and underscores, so no address, name or newline gets in), the exact milestone line shape, `once` milestones and one closure only (nothing after it), closure initiators and the fixed Goodbye reason tokens (known reasons, `other` for a reason this build does not know, `unreadable` for none/empty) and `posix-<code>`; and the Hello's optional `attempt` field: absent on an empty hello, left out when nil, round-tripped, skipped by an older reader, and the initializer's arguments unchanged.

**Compiles:** `Sources/StreamProtocol/*.swift`
