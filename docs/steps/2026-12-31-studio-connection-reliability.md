# Home listener recovery (2026-12-31)

The Studio's advertised home listener became ready, then failed in DNS-SD with `-65568` about a minute after Direct Wireless was offered again. Retrying the same peer-to-peer listener repeated the failure. The separate remote listener is not part of that recovery.

- On that error from an advertised peer-to-peer listener, try the existing home-listener replacement with peer-to-peer omitted. Leave the setting and already accepted sessions alone. Offer peer-to-peer again after ordinary Bonjour registration has been confirmed and the host has been idle for five minutes. A failed probe returns to the same fallback.
- `includePeerToPeer` is fixed for an `NWListener`; the rest and re-offer keep the measured re-registration gap and spare the radio during non-direct streams. No new listener or service is needed in normal operation. Invalidate the old registration before swapping, and say the new one is advertised only on its own registration callback.
- `Scripts/direct-check/live.py` includes a loopback-only `SILL_TEST_REGISTRATION_TIMEOUT=1` case (with a private `SILL_TEST_SERVICE_TYPE`): no service is broadcast, the re-offer gets the Studio's DNS error, and the replacement's confirmation follows later. It checks normal Direct Wireless transitions, the first fallback retry, the independent Remote Access socket, and a subsequent synthetic stream.

Focused host policy checks on the Mac Studio in a private run folder: listener-retry, direct-rest,
service-refresh, and repo-rules (25/25) passed. The three focused mutation suites caught all 120
mutants (31 listener-retry, 35 direct-rest, 54 service-refresh).

On the host-only revision `ef26f70b`, the guarded macOS release build passed and
`Scripts/direct-check/live.py` passed all 16 verdicts. The induced re-offer timeout recovered via
ordinary LAN on the first retry, left Remote Access on the same socket, served the next synthetic
stream, and successfully re-offered Direct Wireless after the fixture's shorter idle grace. The
normal control streamed 645 frames during its 12-second connection spanning a Direct Wireless rest.
No real Bonjour service was broadcast by the outage fixture.

The device keeps home first. Once an eligible saved Mac's home row fails without an answer, it
tries Remote without waiting out the row's redials. It leaves a remote dial in flight alone;
a later move home still proves that route before switching. Foreground retries continue after
120 seconds, with capped delays; a real refusal, TLS mismatch or removal does not qualify. Home
fallback probes are spaced 10, 20, 40, then 60 seconds. The remote-rules timing and route checks
passed (321/321), including the dead listed row, a healthy row, and foreground/background limits.

A device stamps a per-connection random UUID into the optional Hello field. Device logs include
dial, readiness, first list, first frame received, a renderer-reported picture where available,
and closure. A host that receives Hello uses the same UUID for the route, first frame handed
to the connection, and closure; the host cannot correlate a connection that fails before Hello.
The new fields contain fixed reason/route tokens, not addresses or pairing material. A renderer
snapshot subtracts dropped frames before treating any increase as a displayed picture.

Review follow-up: an advertised replacement has a 65-second confirmation deadline in the app;
a binding alone is not recovery. The silent-LAN loopback variant leaves the first ordinary
replacement unanswered, checks that the next backoff is 5 seconds, and checks Remote Access stays
on its original socket. A returning iPad window resets all three home-dial fields together; a late
failure from the prior look cannot restore them. Home deadlines inspect decoded goodbyes and final
errors before fallback. A finished pairing watch no longer holds later taps, and the retained
Metal renderer rearms its first-draw witness on session clear, rejecting queued draws from an old
generation. The Python integration checks for these review items failed before their fixes; the
Swift transition fixture also exercises the production window-reset and deadline bodies.

Second review: a synthetic registration deadline no longer closes the live home socket. The
ordinary retry keeps serving known addresses during backoff, then uses the existing same-port
cancel-and-bind path without waiting for Bonjour to accept connections. The loopback fixture
now dials the original home port during the 5-second backoff and checks on that same connection
for frames after the replacement confirms. On iOS the TLS verifier writes a pending refusal
against its connection before posting to main. The deadline checks it alongside the pending
goodbye; the ordinary close path also honors it. A refusal from a replaced connection does
nothing. Both new source checks failed before the changes. The deterministic Swift fixture
covers the order where the deadline is posted first, then the verifier refuses, then main runs.
