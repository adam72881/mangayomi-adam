import 'package:mangayomi/eval/model/m_bridge.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_discussion_controller.dart';
import 'package:mangayomi/modules/manga/detail/forum/forum_post_card.dart';
import 'package:mangayomi/modules/manga/detail/forum/translation_download.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/forum/forum_history_store.dart';
import 'package:mangayomi/services/forum/forum_page_cache.dart';
import 'package:mangayomi/services/forum/forum_posts.dart';
import 'package:mangayomi/services/forum/forum_video.dart';
import 'package:mangayomi/services/translation/mlkit_translation_engine.dart';
import 'package:mangayomi/services/translation/translation_prefs_store.dart';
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
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _page = 1;
  bool _hasNext = false;
  int? _totalPages;

  String get _threadKey {
    final sourceId = widget.manga.sourceId ?? 0;
    return forumThreadKey(sourceId: sourceId, url: widget.manga.link ?? '');
  }

  @override
  void initState() {
    super.initState();
    widget.controller.refresh = _refresh;
    widget.controller.jumpToPage = _jumpToPage;
    widget.controller.translatePage = _translatePage;
    widget.controller.toggleVideoOnly = _toggleVideoOnly;
    widget.scrollController.addListener(_onScroll);
    _open();
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    super.dispose();
  }

  Future<void> _open() async {
    await forumHistoryStore.load();
    final saved = forumHistoryStore.get(_threadKey);
    widget.controller.markVideoOnly(saved.videoOnly);
    _page = saved.lastReadPage < 1 ? 1 : saved.lastReadPage;
    await _loadPage(_page, replace: true);
    if (saved.discussionScroll > 0 && widget.scrollController.hasClients) {
      widget.scrollController.jumpTo(saved.discussionScroll);
    }
  }

  void _onScroll() {
    if (!widget.scrollController.hasClients) return;
    final position = widget.scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 400) {
      _loadMore();
    }
    _saveScroll();
  }

  Future<void> _saveScroll() async {
    if (!widget.scrollController.hasClients) return;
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
    await _loadPage(1, replace: true, refresh: true);
  }

  Future<void> _loadPage(
    int page, {
    required bool replace,
    bool refresh = false,
  }) async {
    final manga = widget.manga;
    final source = getSource(
      manga.lang ?? '',
      manga.source ?? '',
      manga.sourceId,
      installedOnly: true,
    );
    if (source == null || (manga.link ?? '').isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Fonte non disponibile';
      });
      return;
    }
    setState(() {
      if (replace) _loading = true;
      _error = null;
    });
    try {
      final loaded = await loadForumPage(
        sourceId: source.id ?? 0,
        url: manga.link!,
        page: page,
        cursor: forumCursorForPage(
          page: page,
          previous: forumPageCursors['${source.id}|${manga.link}'],
        ),
        source: source,
        proxyServer: ref.read(androidProxyServerStateProvider),
        refresh: refresh,
      );
      if (!mounted) return;
      if (loaded == null) {
        setState(() {
          _loading = false;
          _error = 'Discussione non disponibile';
        });
        return;
      }
      setState(() {
        if (replace) {
          _posts
            ..clear()
            ..addAll(loaded.posts);
        } else {
          final seen = {for (final post in _posts) post.id};
          for (final post in loaded.posts) {
            if (seen.add(post.id)) _posts.add(post);
          }
        }
        _page = loaded.page ?? page;
        _hasNext = loaded.hasNextPage;
        _totalPages = loaded.totalPages;
        _loading = false;
      });
      await _rememberSeen(loaded.posts);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _rememberSeen(List<MForumPost> posts) async {
    if (posts.isEmpty) return;
    final latest = posts.last.id;
    final current = forumHistoryStore.get(_threadKey);
    widget.controller.markNewPosts(
      forumHasNewPosts(
        latestPostId: latest,
        lastSeenPostId: current.lastSeenPostId,
      ),
    );
    await forumHistoryStore.put(
      _threadKey,
      current.copyWith(
        lastSeenPostId: latest,
        lastReadPostId: current.lastReadPostId ?? posts.first.id,
        lastReadPage: _page,
      ),
    );
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasNext || _loading) return;
    _loadingMore = true;
    await _loadPage(_page + 1, replace: false);
    _loadingMore = false;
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
    await _loadPage(page, replace: true);
  }

  void _toggleVideoOnly() {
    widget.controller.markVideoOnly(!widget.controller.videoOnly);
    setState(() {});
    _saveScroll();
  }

  Future<void> _translatePost(MForumPost post) async {
    await translationPrefsStore.load();
    final manager = translationPackManager();
    var source = 'en';
    try {
      source = await manager.engine.identifyLanguage(post.plainText);
    } catch (_) {}
    if (!mounted) return;
    final ready = await ensureTranslationPacks(
      context,
      source: source,
      target: translationPrefsStore.targetLanguage,
    );
    if (!ready) return;
    try {
      final translated = await manager.translateText(post.plainText);
      if (!mounted) return;
      setState(() => _translated[post.id] = translated);
    } catch (error) {
      botToast('Traduzione non riuscita');
    }
  }

  Future<void> _translatePage() async {
    for (final post in _visiblePosts) {
      await _translatePost(post);
    }
  }

  Future<void> _openVideo(String url) async {
    try {
      final chapter = await chapterForForumVideo(
        manga: widget.manga,
        videoUrl: url,
        title: widget.manga.name,
      );
      if (!mounted || chapter.id == null) return;
      await pushMangaReaderView(context: context, chapter: chapter);
    } catch (_) {
      botToast('Video non disponibile');
    }
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  List<MForumPost> get _visiblePosts =>
      widget.controller.videoOnly ? forumPostsWithVideo(_posts) : _posts;

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: ShioriLoading());
    }
    if (_error != null && _posts.isEmpty) {
      return ShioriEmptyState(
        icon: Symbols.forum_rounded,
        title: 'Discussione non disponibile',
        message: _error,
        actionLabel: 'Riprova',
        onAction: () => _loadPage(_page, replace: true, refresh: true),
      );
    }
    final posts = _visiblePosts;
    if (posts.isEmpty) {
      return const ShioriEmptyState(
        icon: Symbols.forum_rounded,
        title: 'Nessun messaggio',
      );
    }
    return ListView.builder(
      controller: widget.scrollController,
      itemCount: posts.length + (_hasNext ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= posts.length) {
          return const Padding(
            padding: EdgeInsets.all(ShioriSpace.s16),
            child: Center(child: ShioriLoading.inline()),
          );
        }
        final post = posts[index];
        return ForumPostCard(
          post: post,
          translatedText: _translated[post.id],
          onRetry: () => _loadPage(_page, replace: true, refresh: true),
          onOpenVideo: _openVideo,
          onOpenLink: _openLink,
          onJump: () {
            forumHistoryStore.put(
              _threadKey,
              forumHistoryStore
                  .get(_threadKey)
                  .copyWith(lastReadPostId: post.id, lastReadPage: _page),
            );
          },
          onTranslate: () => _translatePost(post),
          onRestore: () => setState(() => _translated.remove(post.id)),
        );
      },
    );
  }
}
