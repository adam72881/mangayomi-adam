/// Live streams often report duration 0 while the picture is already moving.
/// A stall is the absence of playback progress, not a missing total duration.
bool playbackWatchdogFailed({
  required Duration position,
  required bool playing,
  required bool sawProgress,
}) {
  if (sawProgress || playing || position > Duration.zero) return false;
  return true;
}

// Non riaprire una lettura solo perché è lenta. Riprova al massimo una volta
// se l'apertura è fallita e nel frattempo sono arrivati dati.
bool torrentRetryNeeded({
  required bool playingTorrent,
  required bool playbackStarted,
  required bool openFailed,
  required bool receivedData,
}) => playingTorrent && !playbackStarted && openFailed && receivedData;

bool playbackHasStarted({required Duration position, required bool playing}) =>
    playing || position > Duration.zero;

/// Watch time counts only while the picture is actually advancing.
bool watchTimeShouldAccumulate({
  required bool playing,
  required bool buffering,
}) => playing && !buffering;

/// Resume point after an expired URL is refreshed: the position held when the
/// error arrived, not the older checkpoint last written to the database.
Duration recoveryResumePosition(Duration positionBeforeError) =>
    positionBeforeError;

/// Questi messaggi riguardano l'avanzamento richiesto e non l'apertura del
/// flusso. Se il video non parte davvero rimane attivo il controllo di avvio.
bool isSeekWarning(String message) => RegExp(
  r'cannot seek in this stream|not seekable|stream is unseekable|force-seekable|seeking (?:is )?not supported',
  caseSensitive: false,
).hasMatch(message);

bool playbackFailureStillApplies({
  required int attempt,
  required int currentAttempt,
  required int progress,
  required int currentProgress,
  required bool completed,
}) => attempt == currentAttempt && progress == currentProgress && !completed;
