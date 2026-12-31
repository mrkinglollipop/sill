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
