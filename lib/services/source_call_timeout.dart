/// How long one extension method call may run.
///
/// A `Client` HTTP call can wait up to 120 seconds (`timeoutMs` is clamped to
/// that). Gofile and similar sources wait up to 55 seconds on a first attempt,
/// then retry. Aborting the whole source call at 40 seconds killed those
/// requests mid-flight and left the isolate pool unusable until the app was
/// restarted.
///
/// Keep this equal to the HTTP clamp so an extension that uses the documented
/// maximum HTTP timeout can still finish. The host waits a few seconds longer
/// so the worker can dispose the runtime and answer before the host restarts
/// that worker.
const Duration sourceCallTimeout = Duration(seconds: 120);

/// Host-side wait. Longer than [sourceCallTimeout] so a timed-out worker can
/// clean up and reply instead of being killed while a write or HTTP call is
/// still open.
const Duration sourceCallHostTimeout = Duration(seconds: 125);

/// After a cancel, how long the host waits for the worker to abort before it
/// replaces that worker.
const Duration sourceCallCancelGrace = Duration(milliseconds: 950);
