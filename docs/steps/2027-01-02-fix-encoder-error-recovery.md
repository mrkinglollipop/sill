# Recover from sustained encoder errors

Base and unchanged January 2 trial: `dd722ca25cba6b640fe58a38cb276bc4b87decba`.

VideoToolbox can reject a frame on submission, or accept it and call back with an
error. Both release the mailbox slot; the old watchdog only times a slot that
stays occupied. The bounded forced-keyframe retry does not rebuild the encoder.
The viewer can therefore remain connected without new pictures. The private
Studio log snapshot does not show this failure: its only error-bearing interval
had six errors and 97 outputs, and no interval reported an outright refusal.

The existing VideoToolbox stand-in reproduced this on the base: neither error
path reported a watchdog failure on hardware or on software. Keep failure
timing at the live encoder, not in the coordinator's
recovery policy: only a continuous run of errors on new pictures can trip it.
A good encode, a gap in failures, or a session change breaks the run. A locked
Mac and probes do not use this check. Retired streams' error reports must not
change the current stream's encoder mode. A triggered watchdog uses the same
fallback, probe and software retry paths as before.

Verification on the Studio: Mac `SillHost` Release; the mailbox and slow-state
suites (38/38 and 35/35 mutations caught), LockPolicy, automatic Away quality,
and capture restart. The two isolated software-only watchdog loopbacks each
passed 18/18: four failures, one terminal stop, a fresh capture after cooldown,
and resumed frames on the original connection (1,287 after hangs, 1,289 after
refusals). They ran without the timing lock, 08:01:24–08:02:26 and
08:02:26–08:03:28 EST on January 2. No hardware encoder or installed app was
used by these fixtures.
The full encoder stand-in passed 156 checks, plus 12 with slow-session
replacement disabled. On the trial revision the four new refusal/callback
cases failed all eight watchdog assertions. With the fix, all four report
once at about 1.5 seconds, and the checks for a good frame, idle gaps, a still
picture, a session replacement, and lock/unlock pass. The stand-in ran
08:03:33–08:05:46 EST and links no VideoToolbox.
Independent review caught one additional race: a layer change requests the
replacement before it exists for the watchdog to see. On the first draft,
a 1.25-second construction delay lost the replacement, and the watchdog for a
slower construction fired 0.58 seconds after the request. A real layer change
now clears the old error run before releasing the lock; slow-state replacement
already does this on its deciding good frame. The pending replacement gets one
fresh error window but cannot suppress recovery indefinitely. The coordinator
wiring checks also pin the lock and placeholder exclusion and the requirement
that a prompt-error report belong to the live encoder after a switch.
On the follow-up, the Mac Release build and 613 capture checks passed. The
encoder stand-in passed 157 checks and 12 with recycling off; the 1.25-second
replacement took over, while the 2.75-second construction did not hold off
recovery. All 47 coordinator wiring checks passed and the three new mutants
were caught. The prompt-refusal loopback passed 18/18 again, 08:28:43–08:29:45 EST,
and the original viewer received 1,283 frames after the terminal stop.