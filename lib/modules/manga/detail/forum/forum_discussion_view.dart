import 'dart:async';
import 'dart:io' show Platform;

import 'package:mangayomi/services/source_error_message.dart';
import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_discussion_controller.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_post_card.dart';
import 'package:mangayomi/modules/manga/detail/forum/translation_download.dart';
import 'package:mangayomi/modules/webview/webview.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/folder_navigation.dart';
import 'package:mangayomi/services/forum/forum_history_store.dart';
import 'package:mangayomi/services/forum/forum_page_cache.dart';
import 'package:mangayomi/services/forum/forum_posts.dart';
import 'package:mangayomi/services/forum/forum_video.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/services/translation/mlkit_translation_engine.dart';
import 'package:mangayomi/services/translation/translation_prefs_store.dart';
import 'package:mangayomi/utils/chapter_entry.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shiori/shiori.dart';
import 'package:url_launcher/url_launcher.dart';

class ForumDiscussionView extends ConsumerStatefulWidget {
  const ForumDiscussionView({
    super.key,
    required this.manga,
    required this.controller,
    required this.scrollController,
  });

  final Manga manga;
  final ForumDiscussionController controller;
  final ScrollController scrollController;

  @override
  ConsumerState<ForumDiscussionView> createState() =>
      _ForumDiscussionViewState();
}

class _ForumDiscussionViewState extends ConsumerState<ForumDiscussionView> {
  final _posts = <MForumPost>[];
  final _translated = <String, String>{};
  final _pageByPost = <String, int>{};
  final _visited = <ForumRequest>{};
  static const ForumRequest _first = (page: 1, cursor: null);
  ForumRequest? _next;
  ForumRequest _retry = _first;
  bool _retryReplace = true;
  bool _loading = true;
  bool _translating = false;
  bool _openingVideo = false;
  Future<void>? _savingEpisodes;
  int _pagesWithoutNewPosts = 0;
  int _request = 0;
  late int _session;
  int _page = 1;
  int? _totalPages;
  String? _error;
  Timer? _saveTimer;

  String get _threadKey {
    final sourceId = widget.manga.sourceId ?? 0;
    return forumThreadKey(sourceId: sourceId, url: widget.manga.link ?? '');
  }

  @override
  void initState() {
    super.initState();
    _session = forumPageCache.sessionRevision(widget.manga.sourceId ?? 0);
    sourceSessionRevision.addListener(_onSessionChanged);
    widget.controller.refresh = _refresh;
    widget.controller.jumpToPage = _jumpToPage;
    widget.controller.translatePage = _translatePage;
    widget.controller.toggleVideoOnly = _toggleVideoOnly;
    widget.scrollController.addListener(_onScroll);
    _open();
  }

  @override
  void dispose() {
    sourceSessionRevision.removeListener(_onSessionChanged);
    _saveTimer?.cancel();
    widget.scrollController.removeListener(_onScroll);
    widget.controller
      ..refresh = null
      ..jumpToPage = null
      ..translatePage = null
      ..toggleVideoOnly = null;
    super.dispose();
  }

  void _onSessionChanged() {
    final session = forumPageCache.sessionRevision(widget.manga.sourceId ?? 0);
    if (!mounted || _session == session) return;
    _session = session;
    _posts.clear();
    _translated.clear();
    _pageByPost.clear();
    _visited.clear();
    _next = null;
    _totalPages = null;
    _page = 1;
    _retry = _first;
    _retryReplace = true;
    unawaited(_loadPage(_first, replace: true, refresh: true));
  }

  Future<void> _open() async {
    await forumHistoryStore.load();
    if (!mounted || _request != 0) return;
    final saved = forumHistoryStore.get(_threadKey);
    widget.controller.markVideoOnly(saved.videoOnly);
    await _loadPage(_first, replace: true, history: saved);
  }

  void _onScroll() {
    if (!widget.scrollController.hasClients || _loading) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 350), _saveScroll);
  }

  Future<void> _saveScroll() async {
    if (!mounted || !widget.scrollController.hasClients) return;
    final current = forumHistoryStore.get(_threadKey);
    await forumHistoryStore.put(
      _threadKey,
      current.copyWith(
        discussionScroll: widget.scrollController.offset,
        lastReadPage: _page,
        videoOnly: widget.controller.videoOnly,
      ),
    );
  }

  Future<void> _refresh() async {
    forumPageCache.clearThread(
      sourceId: widget.manga.sourceId ?? 0,
      url: widget.manga.link ?? '',
    );
    await _loadPage(_first, replace: true, refresh: true);
  }

  Future<void> _loadPage(
    ForumRequest start, {
    required bool replace,
    bool refresh = false,
    ForumThreadState? history,
  }) async {
    final manga = widget.manga;
    final epoch = ++_request;
    var request = start;
    _saveTimer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final source = getSource(
        manga.lang ?? '',
        manga.source ?? '',
        manga.sourceId,
        installedOnly: true,
      );
      if (source == null || (manga.link ?? '').isEmpty) {
        throw Exception('Fonte non disponibile');
      }
      final proxy = ref.read(androidProxyServerStateProvider);
      final seen = replace ? <ForumRequest>{} : {..._visited};
      final ids = replace ? <String>{} : _posts.map((post) => post.id).toSet();
      // Non proseguire indefinitamente se il forum restituisce pagine vuote o ripetute.
      for (var attempt = 0; attempt < 3; attempt++) {
        if (!seen.add(request)) {
          throw Exception('La fonte ha ripetuto la stessa pagina.');
        }
        final loaded = await loadForumPage(
          sourceId: source.id ?? 0,
          url: manga.link!,
          page: request.page,
          cursor: request.cursor,
          source: source,
          proxyServer: proxy,
          refresh: refresh,
        );
        if (!mounted || epoch != _request) return;
        if (loaded == null) throw Exception('Discussione non disponibile');
        final page = loaded.page ?? request.page;
        final next = forumContinuation(loaded, request);
        if (loaded.hasNextPage && (next == null || seen.contains(next))) {
          throw Exception('Il sito non ha indicato una nuova pagina valida.');
        }
        final posts = manga.sourceId == socialMediaGirlsSourceId
            ? loaded.posts.map(socialForumPost)
            : loaded.posts;
        final fresh = posts
            .where((post) => post.id.isEmpty || ids.add(post.id))
            .toList();
        if (fresh.isEmpty && next != null && attempt < 2) {
          request = next;
          continue;
        }
        // La scheda Video può essere in pausa e usare un altro motore JS.
        // Sincronizza soltanto i riferimenti della pagina già ricevuta.
        bool obsolete() =>
            !mounted ||
            epoch != _request ||
            _session != forumPageCache.sessionRevision(manga.sourceId ?? 0);
        if (obsolete()) return;
        final hasMedia =
            manga.sourceId == socialMediaGirlsSourceId &&
            fresh.any(
              (post) => post.blocks.any((b) => b.isVideo || b.type == 'folder'),
            );
        setState(() {
          if (replace) {
            _posts.clear();
            _pageByPost.clear();
            _translated.clear();
          }
          _visited
            ..clear()
            ..addAll(seen);
          final visible = widget.controller.videoOnly
              ? forumPostsWithVideo(fresh)
              : fresh;
          _pagesWithoutNewPosts = visible.isEmpty
              ? (replace ? 1 : _pagesWithoutNewPosts + 1)
              : 0;
          _posts.addAll(fresh);
          for (final post in fresh) {
            _pageByPost[post.id] = page;
          }
          _page = page;
          _next = next;
          _totalPages = loaded.totalPages ?? (replace ? null : _totalPages);
          // Mostra subito tutti i messaggi. Soltanto l'avanzamento automatico
          // e il lettore attendono la scrittura degli episodi nel database.
          _loading = hasMedia;
        });
        if (replace) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || epoch != _request) return;
            final controller = widget.scrollController;
            if (!controller.hasClients) return;
            final offset = history?.lastReadPage == page
                ? history!.discussionScroll
                : 0.0;
            controller.jumpTo(
              offset.clamp(0.0, controller.position.maxScrollExtent).toDouble(),
            );
          });
        }
        if (hasMedia) {
          Future<void> saveVisiblePage() async {
            await WidgetsBinding.instance.endOfFrame;
            if (obsolete()) return;
            try {
              await syncSocialForumEpisodes(
                manga: manga,
                posts: fresh,
                stopped: obsolete,
              );
            } catch (_) {
              if (!obsolete()) {
                botToast(
                  'Episodi non salvati. Aggiorna la discussione per riprovare.',
                );
              }
            }
          }

          final pending = _savingEpisodes = saveVisiblePage();
          await pending;
          if (_savingEpisodes == pending) _savingEpisodes = null;
          if (obsolete()) return;
          setState(() => _loading = false);
        }
        await _rememberSeen(fresh, opening: start == _first);
        return;
      }
    } catch (error) {
      if (!mounted || epoch != _request) return;
      setState(() {
        _loading = false;
        _retry = request;
        _retryReplace = replace;
        _error = describeSourceError(error, sourceName: manga.source).reason;
      });
    }
  }

  Future<void> _rememberSeen(
    List<MForumPost> posts, {
    required bool opening,
  }) async {
    if (posts.isEmpty) return;
    final current = forumHistoryStore.get(_threadKey);
    String? latest;
    if (opening || _page == _totalPages) {
      final descending = _next != null && _next!.page < _page;
      latest = descending ? posts.first.id : posts.last.id;
      widget.controller.markNewPosts(
        forumHasNewPosts(
          latestPostId: latest,
          lastSeenPostId: current.lastSeenPostId,
        ),
      );
    }
    await forumHistoryStore.put(
      _threadKey,
      current.copyWith(
        lastSeenPostId: latest,
        lastReadPostId: posts.first.id,
        lastReadPage: _page,
        videoOnly: widget.controller.videoOnly,
      ),
    );
  }

  void _loadMore() {
    final request = _next;
    if (!_loading && _error == null && request != null) {
      _loadPage(request, replace: false);
    }
  }

  void _goTo(int page) {
    if (!mounted || page < 1 || (_totalPages != null && page > _totalPages!)) {
      return;
    }
    _loadPage(forumJump(page), replace: true);
  }

  Future<void> _jumpToPage() async {
    final raw = await showShioriPrompt(
      context,
      title: 'Vai a pagina',
      confirmLabel: 'Vai',
      keyboardType: TextInputType.number,
      validator: (text) =>
          parseForumPageNumber(text, totalPages: _totalPages) == null
          ? 'Numero di pagina non valido'
          : null,
    );
    final page = parseForumPageNumber(raw ?? '', totalPages: _totalPages);
    if (page == null) return;
    _goTo(page);
  }

  void _toggleVideoOnly() {
    _pagesWithoutNewPosts = 0;
    widget.controller.markVideoOnly(!widget.controller.videoOnly);
    setState(() {});
    _saveScroll();
  }

  Future<bool> _translatePost(MForumPost post) async {
    if (post.plainText.isEmpty || _translated.containsKey(post.id)) return true;
    try {
      await translationPrefsStore.load();
      final manager = translationPackManager();
      var source = 'en';
      try {
        source = await manager.engine.identifyLanguage(post.plainText);
      } catch (_) {}
      if (!mounted || !_posts.contains(post)) return false;
      final ready = await ensureTranslationPacks(
        context,
        source: source,
        target: translationPrefsStore.targetLanguage,
      );
      if (!ready || !mounted) return false;
      final translated = await manager.translateText(post.plainText);
      if (!mounted || !_posts.contains(post)) return false;
      setState(() => _translated[post.id] = translated);
      return true;
    } catch (_) {
      if (mounted) botToast('Traduzione non riuscita');
      return false;
    }
  }

  Future<void> _translatePage() async {
    if (_translating) return;
    final current = _posts
        .where((post) => _pageByPost[post.id] == _page)
        .toList();
    setState(() => _translating = true);
    try {
      for (final post in current) {
        if (!mounted || !await _translatePost(post)) break;
      }
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }

  Future<void> _openVideo(MForumPost post, String url) async {
    if (_openingVideo) return;
    _openingVideo = true;
    try {
      final pending = _savingEpisodes;
      if (pending != null) {
        final epoch = _request;
        await pending;
        if (!mounted || epoch != _request) return;
      }
      final video = post.videoFor(url);
      final chapter = await chapterForForumVideo(
        manga: widget.manga,
        videoUrl: url,
        title: video?.title ?? widget.manga.name,
        episodeId: video?.episodeId,
        thumbnailUrl: video?.thumbnailUrl,
        dateUpload: post.dateUpload,
      );
      if (!mounted || chapter.id == null) return;
      await pushMangaReaderView(context: context, chapter: chapter);
    } catch (_) {
      if (mounted) botToast('Video non disponibile');
    } finally {
      _openingVideo = false;
    }
  }

  Future<void> _openForumConfirmation(MForumPost post, String url) async {
    final manga = widget.manga;
    final session = _session;
    bool obsolete() =>
        !mounted ||
        _session != session ||
        session != forumPageCache.sessionRevision(manga.sourceId ?? 0) ||
        !_posts.contains(post) ||
        manga.id != widget.manga.id ||
        manga.link != widget.manga.link;
    // La conferma rimane un'azione dell'utente sul sito. Non risolvere
    // reindirizzamenti in background né leggere cookie o parametri privati.
    final selected = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => MangaWebView(
          url: url,
          title: 'Conferma sul forum',
          selectionLabel: (value) {
            final item = socialForumMedia(value);
            if (item == null) return null;
            return item.isVideo ? 'Apri video' : 'Apri cartella';
          },
        ),
      ),
    );
    if (obsolete() || selected == null) return;
    final media = socialForumMedia(selected);
    if (media == null) return;
    final confirmed = MForumPost(
      id: post.id,
      dateUpload: post.dateUpload,
      blocks: [media],
    );
    await syncSocialForumEpisodes(
      manga: manga,
      posts: [confirmed],
      stopped: obsolete,
    );
    if (obsolete()) return;
    final updated = confirmedSocialForumPost(post, url, media);
    if (updated != post) {
      setState(() {
        _posts[_posts.indexOf(post)] = updated;
      });
    }
    if (media.isVideo) {
      await _openVideo(confirmed, media.url!);
    } else if (mounted) {
      await openForumFolder(context, manga, media.url!);
    }
  }

  Future<void> _openLink(MForumPost post, String url) async {
    final uri = Uri.tryParse(url);
    try {
      if (await openForumFolder(context, widget.manga, url)) return;
      if (!mounted) return;
      final inside =
          widget.manga.sourceId == socialMediaGirlsSourceId &&
          (Platform.isIOS || Platform.isAndroid);
      if (inside && uri != null && socialForumConfirmation(uri)) {
        await _openForumConfirmation(post, url);
        return;
      }
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          await launchUrl(
            uri,
            mode: inside
                ? LaunchMode.inAppBrowserView
                : LaunchMode.externalApplication,
          )) {
        return;
      }
    } catch (_) {}
    if (mounted) botToast('Impossibile aprire il collegamento');
  }

  Widget _controls() {
    final pageText = _totalPages == null
        ? 'Pagina $_page'
        : 'Pagina $_page di $_totalPages';
    final only = widget.controller.videoOnly;
    final canAdvance = _totalPages != null
        ? _page < _totalPages!
        : _next != null;
    return Material(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 1),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Pagina precedente',
            icon: const Icon(Symbols.chevron_left_rounded),
            onPressed: _loading || _page <= 1 ? null : () => _goTo(_page - 1),
          ),
          Expanded(
            child: InkWell(
              onTap: _loading ? null : _jumpToPage,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(pageText, style: context.shiori.text.row),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Pagina successiva',
            icon: const Icon(Symbols.chevron_right_rounded),
            onPressed: _loading || !canAdvance ? null : () => _goTo(_page + 1),
          ),
          IconButton(
            tooltip: 'Traduci pagina',
            icon: _translating
                ? const ShioriLoading.inline()
                : const Icon(Symbols.translate_rounded),
            onPressed: _translating || _loading || _posts.isEmpty
                ? null
                : _translatePage,
          ),
          Expanded(
            child: Semantics(
              button: true,
              toggled: only,
              child: InkWell(
                onTap: _toggleVideoOnly,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: ShioriSpace.s12,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          only
                              ? Symbols.check_box_rounded
                              : Symbols.check_box_outline_blank_rounded,
                          color: only
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        const SizedBox(width: ShioriSpace.s4),
                        Text('Solo con video', style: context.shiori.text.meta),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: ShioriSpace.s8),
        ],
      ),
    );
  }

  void _retryPage() => _loadPage(_retry, replace: _retryReplace, refresh: true);

  @override
  Widget build(BuildContext context) {
    final posts = widget.controller.videoOnly
        ? forumPostsWithVideo(_posts)
        : _posts;
    return Column(
      children: [
        _controls(),
        if (_error != null && _posts.isNotEmpty)
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Row(
              children: [
                const SizedBox(width: ShioriSpace.s12),
                Expanded(child: Text(_error!, style: context.shiori.caption)),
                ShioriButton.quiet(label: 'Riprova', onPressed: _retryPage),
              ],
            ),
          ),
        Expanded(child: _body(posts)),
      ],
    );
  }

  Widget _body(List<MForumPost> posts) {
    if (_loading && _posts.isEmpty) return const Center(child: ShioriLoading());
    if (_error != null && _posts.isEmpty) {
      return ShioriEmptyState(
        icon: Symbols.forum_rounded,
        title: 'Discussione non disponibile',
        message: _error,
        actionLabel: 'Riprova',
        onAction: _retryPage,
      );
    }
    if (posts.isEmpty &&
        (_next == null || _error != null || _pagesWithoutNewPosts >= 3)) {
      if (_loading) return const Center(child: ShioriLoading());
      return ShioriEmptyState(
        icon: Symbols.forum_rounded,
        title: widget.controller.videoOnly
            ? 'Nessun messaggio con video'
            : 'Nessun messaggio',
        message: _next == null ? null : 'Cambia pagina con le frecce in alto.',
      );
    }
    return ForumAutoPages(
      controller: widget.scrollController,
      enabled:
          !_loading &&
          _next != null &&
          _error == null &&
          _pagesWithoutNewPosts < 3,
      onNext: _loadMore,
      child: ListView.builder(
        controller: widget.scrollController,
        itemCount: posts.length + (_loading ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= posts.length) {
            return const Padding(
              padding: EdgeInsets.all(ShioriSpace.s12),
              child: Center(child: ShioriLoading.inline()),
            );
          }
          final post = posts[index];
          return ForumPostCard(
            key: ValueKey(post.id),
            manga: widget.manga,
            post: post,
            translatedText: _translated[post.id],
            onRetry: () => _loadPage(
              forumJump(_pageByPost[post.id] ?? _page),
              replace: true,
              refresh: true,
            ),
            onOpenVideo: (url) => _openVideo(post, url),
            onOpenLink: (url) => _openLink(post, url),
            onTranslate: () => _translatePost(post),
            onRestore: () => setState(() => _translated.remove(post.id)),
          );
        },
      ),
    );
  }
}

// Una lista corta non genera un evento di scroll. Controllare anche dopo
// il layout evita il blocco quando l'ultima pagina ha un solo messaggio.
class ForumAutoPages extends StatefulWidget {
  const ForumAutoPages({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onNext,
    required this.child,
  });
  final ScrollController controller;
  final bool enabled;
  final VoidCallback onNext;
  final Widget child;

  @override
  State<ForumAutoPages> createState() => _ForumAutoPagesState();
}

class _ForumAutoPagesState extends State<ForumAutoPages> {
  bool _pending = false;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_schedule);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.valuesOf(context).enabled;
    _schedule();
  }

  @override
  void didUpdateWidget(ForumAutoPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_schedule);
      widget.controller.addListener(_schedule);
    }
    _schedule();
  }

  void _schedule() {
    if (_pending || !_active || !widget.enabled) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (!mounted ||
          !_active ||
          !widget.enabled ||
          widget.controller.positions.length != 1) {
        return;
      }
      final position = widget.controller.position;
      if (!position.hasContentDimensions) return;
      if (position.maxScrollExtent <= 0 ||
          (position.pixels > 0 && position.extentAfter < 250)) {
        widget.onNext();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) _schedule();
          return false;
        },
        child: widget.child,
      );
}
