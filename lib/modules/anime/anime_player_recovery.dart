part of 'anime_player_view.dart';

mixin _AnimePlaybackRecovery on riv.ConsumerState<AnimeStreamPage> {
  _AnimeStreamPageState get _page => this as _AnimeStreamPageState;

  bool _sawPlaybackProgress = false;
  bool _videoRefreshAttempted = false;
  bool _videoRecoveryRunning = false;
  String? _playbackFailure;
  Timer? _playbackWatchdog;
  Timer? _failureTimer;
  int _mediaAttempt = 0;
  int _progressRevision = 0;
  Duration _lastPosition = Duration.zero;

  void _considerFailure(String error) {
    if (!mounted || isSeekWarning(error) || _failureTimer?.isActive == true) {
      return;
    }
    final attempt = _mediaAttempt;
    final progress = _progressRevision;
    // mpv emette anche avvisi durante una riproduzione regolare. Aspetta
    // un aggiornamento della posizione prima di interrompere la visione.
    _failureTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted ||
          !playbackFailureStillApplies(
            attempt: attempt,
            currentAttempt: _mediaAttempt,
            progress: progress,
            currentProgress: _progressRevision,
            completed: _page._player.state.completed,
          )) {
        return;
      }
      if (_page._playingTorrent) {
        final state = _page._torrentStatus;
        if (!_page._torrentRetryAttempted &&
            torrentRetryNeeded(
              playingTorrent: true,
              playbackStarted: _sawPlaybackProgress,
              openFailed: error.toLowerCase().contains('failed to open'),
              receivedData: (state?.transferred ?? 0) > 0,
            )) {
          _page._torrentRetryAttempted = true;
          unawaited(
            _page._openMedia(_page._video.value!, _page._currentPosition.value),
          );
          return;
        }
        final failure = torrentPlaybackError(error, state);
        setState(
          () => _playbackFailure = '${failure.reason}\n${failure.detail}',
        );
        return;
      }
      final classified = describePlaybackError(error);
      setState(
        () => _playbackFailure = '${classified.reason}\n${classified.detail}',
      );
      unawaited(_recoverExpiredVideo(error));
    });
  }

  void _watchNewMedia(Duration start) {
    _mediaAttempt++;
    if (_playbackFailure != null && mounted) {
      setState(() => _playbackFailure = null);
    }
    _lastPosition = start;
    _sawPlaybackProgress = false;
    _failureTimer?.cancel();
    _playbackWatchdog?.cancel();
    _playbackWatchdog = Timer(
      Duration(seconds: _page._playingTorrent ? 90 : 25),
      () {
        if (!mounted || _playbackFailure != null || _sawPlaybackProgress) {
          return;
        }
        if (!playbackWatchdogFailed(
          position: _page._player.state.position > start
              ? _page._player.state.position
              : Duration.zero,
          playing:
              !_page._playingTorrent &&
              _page._player.state.playing &&
              !_page._player.state.buffering,
          sawProgress: _sawPlaybackProgress,
        )) {
          return;
        }
        if (_page._playingTorrent) {
          setState(
            () => _playbackFailure = torrentPlaybackError(
              'Attesa dati scaduta',
              _page._torrentStatus,
            ).reason,
          );
          return;
        }
        final classified = describePlaybackError('timeout');
        setState(
          () => _playbackFailure = '${classified.reason}\n${classified.detail}',
        );
      },
    );
  }

  void _observeProgress(Duration position) {
    if (position > _lastPosition && position > Duration.zero) {
      _progressRevision++;
      _sawPlaybackProgress = true;
      _failureTimer?.cancel();
      if (mounted && _playbackFailure != null) {
        setState(() => _playbackFailure = null);
      }
    }
    _lastPosition = position;
  }

  Future<void> _refreshTorrentStatus() async {
    if (!_page._playingTorrent) return;
    final hash = torrentInfoHash(_page._video.value?.videoTrack?.id);
    if (hash.isEmpty) return;
    final updated = await _page._torrentSampler.refresh(hash);
    if (mounted && updated) setState(() {});
  }

  Future<void> _recoverExpiredVideo(String error) async {
    if (_videoRecoveryRunning || !isExpiredVideoFailure(error)) return;
    final attempt = _mediaAttempt;
    final progress = _progressRevision;
    _videoRecoveryRunning = true;
    final resumeAt = recoveryResumePosition(_page._currentPosition.value);
    try {
      if (!_videoRefreshAttempted) {
        _videoRefreshAttempted = true;
        ref.invalidate(getVideoListProvider(episode: _page.widget.episode));
        final fresh = await ref.read(
          getVideoListProvider(episode: _page.widget.episode).future,
        );
        if (!mounted ||
            attempt != _mediaAttempt ||
            progress != _progressRevision) {
          return;
        }
        final videos = fresh.$1;
        if (videos.isNotEmpty) {
          final currentQuality = _page._video.value?.videoTrack?.title;
          final match = videos.cast<vid.Video?>().firstWhere(
            (video) => video?.quality == currentQuality,
            orElse: () => videos.first,
          )!;
          final prefs = VideoPrefs(
            videoTrack: VideoTrack(match.url, match.quality, match.quality),
            headers: match.headers,
            isLocal: false,
          );
          _page._video.value = prefs;
          await _page._openMedia(prefs, resumeAt);
          if (mounted) setState(() => _playbackFailure = null);
        }
      }
    } catch (_) {
      // The existing player error stays visible if the refresh also fails.
    } finally {
      _videoRecoveryRunning = false;
    }
  }
}
