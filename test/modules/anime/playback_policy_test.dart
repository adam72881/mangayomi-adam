import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/anime/utils/playback_policy.dart';
import 'package:mangayomi/utils/hls_url.dart';

void main() {
  test('139: un avviso sullo spostamento non interrompe il video', () {
    expect(
      isSeekWarning(
        'Cannot seek in this stream. You can force it with --force-seekable=yes.',
      ),
      isTrue,
    );
    expect(isSeekWarning('HTTP 403 Forbidden'), isFalse);
    bool valid(int attempt, int progress) => playbackFailureStillApplies(
      attempt: 1,
      currentAttempt: attempt,
      progress: 2,
      currentProgress: progress,
      completed: false,
    );
    expect(valid(1, 3), isFalse);
    expect(valid(2, 2), isFalse);
    expect(valid(1, 2), isTrue);
  });
  test('a live stream with duration 0 is not a stall once playback moves', () {
    expect(
      playbackWatchdogFailed(
        position: const Duration(seconds: 3),
        playing: true,
        sawProgress: true,
      ),
      isFalse,
    );
    expect(
      playbackWatchdogFailed(
        position: Duration.zero,
        playing: true,
        sawProgress: false,
      ),
      isFalse,
    );
    expect(
      playbackWatchdogFailed(
        position: Duration.zero,
        playing: false,
        sawProgress: false,
      ),
      isTrue,
    );
  });

  test('recovery resumes from the position held before the error', () {
    const before = Duration(minutes: 12, seconds: 4);
    expect(recoveryResumePosition(before), before);
  });

  test('Il torrent lento non viene interrotto; recupero solo dopo un errore e con dati', () {
    bool retry(bool started, bool error, bool data) => torrentRetryNeeded(
      playingTorrent: true,
      playbackStarted: started,
      openFailed: error,
      receivedData: data,
    );
    expect(retry(true, true, true), isFalse);
    expect(retry(false, false, true), isFalse);
    expect(retry(false, true, false), isFalse);
    expect(retry(false, true, true), isTrue);
  });

  test('HLS detection ignores query strings and letter case', () {
    expect(
      isHlsPlaylistUrl('https://cdn.example/a/Index.M3U8?token=1'),
      isTrue,
    );
    expect(isHlsPlaylistUrl('https://cdn.example/a/video.m3u?x=1'), isTrue);
    expect(
      isHlsPlaylistUrl('https://cdn.example/a/video.mp4?file=x.m3u8'),
      isFalse,
    );
  });

  test('watch time accumulates only while playing and not buffering', () {
    expect(watchTimeShouldAccumulate(playing: true, buffering: false), isTrue);
    expect(
      watchTimeShouldAccumulate(playing: false, buffering: false),
      isFalse,
    );
    expect(watchTimeShouldAccumulate(playing: true, buffering: true), isFalse);
  });
}
