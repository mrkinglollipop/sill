# `away-pacing-route`

**Checks:** remote-door video uses the new queue only for a session classified away. A TLS connection using a LAN address keeps the pre-existing remote-door pacing. The source gate uses the same route classification.

**Compiles:** nothing; reads the route dispatch in `StreamServer.swift`.
