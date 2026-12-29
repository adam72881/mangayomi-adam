part of 'anime_player_view.dart';

mixin _AnimePlaybackRecovery on riv.ConsumerState<AnimeStreamPage> {
  _AnimeStreamPageState get _page => this as _AnimeStreamPageState;

  Future<void> _refreshTorrentStatus() async {
    if (!_page._playingTorrent) return;
    final hash = torrentInfoHash(_page._video.value?.videoTrack?.id);
    if (hash.isEmpty) return;
    final updated = await _page._torrentSampler.refresh(hash);
    if (mounted && updated) setState(() {});
  }

  Future<void> _recoverExpiredVideo(String error) async {
    if (_page._videoRecoveryRunning || !isExpiredVideoFailure(error)) return;
    _page._videoRecoveryRunning = true;
    final resumeAt = recoveryResumePosition(_page._currentPosition.value);
    try {
      if (!_page._videoRefreshAttempted) {
        _page._videoRefreshAttempted = true;
        ref.invalidate(getVideoListProvider(episode: _page.widget.episode));
        final fresh = await ref.read(
          getVideoListProvider(episode: _page.widget.episode).future,
        );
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
          if (mounted) setState(() => _page._playbackFailure = null);
        }
      }
    } catch (_) {
      // The existing player error stays visible if the refresh also fails.
    } finally {
      _page._videoRecoveryRunning = false;
    }
  }
}
