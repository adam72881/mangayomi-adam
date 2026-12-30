import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/manga/detail/manga_details_view.dart';
import 'package:mangayomi/modules/manga/detail/providers/update_manga_detail_providers.dart';
import 'package:mangayomi/modules/manga/detail/providers/isar_providers.dart';
import 'package:mangayomi/modules/widgets/error_text.dart';
import 'package:mangayomi/modules/widgets/progress_center.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/photo_filter.dart';
import 'package:mangayomi/services/episode_pages.dart';
import 'package:mangayomi/services/source_login.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';

class MangaReaderDetail extends ConsumerStatefulWidget {
  final int mangaId;
  const MangaReaderDetail({super.key, required this.mangaId});

  @override
  ConsumerState<MangaReaderDetail> createState() => _MangaReaderDetailState();
}

class _MangaReaderDetailState extends ConsumerState<MangaReaderDetail> {
  @override
  void initState() {
    super.initState();
    sourceSessionRevision.addListener(_onSourceSessionChanged);
    asianPlaybackRevision.addListener(_onPlaybackChanged);
    episodeProgressRevision.addListener(_refreshAfterLoad);
    _init();
  }

  @override
  void dispose() {
    sourceSessionRevision.removeListener(_onSourceSessionChanged);
    asianPlaybackRevision.removeListener(_onPlaybackChanged);
    episodeProgressRevision.removeListener(_refreshAfterLoad);
    super.dispose();
  }

  bool _pendingPlaybackChange = false;

  void _onPlaybackChanged() {
    final manga = mangaRepository.findById(widget.mangaId);
    if (!mounted || !isAsianTorrentTitle(manga?.sourceId, manga?.link)) return;
    _pendingPlaybackChange = true;
    _refreshAfterLoad();
  }

  void _refreshAfterLoad() {
    if (!_pendingPlaybackChange ||
        !mounted ||
        _isLoading ||
        episodeRefreshLoads.containsKey(widget.mangaId)) {
      return;
    }
    _pendingPlaybackChange = false;
    scheduleMicrotask(() {
      if (mounted) unawaited(_reload(widget.mangaId));
    });
  }

  void _onSourceSessionChanged() {
    if (!mounted || _isLoading) return;
    final manga = mangaRepository.findById(widget.mangaId);
    if (manga == null) return;
    unawaited(
      ref.read(
        updateMangaDetailProvider(mangaId: manga.id, isInit: false).future,
      ),
    );
  }

  Future<void> _init() async {
    // Wait for the widget tree to settle before loading detail
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await ref.read(
      updateMangaDetailProvider(mangaId: widget.mangaId, isInit: true).future,
    );
    if (photoOnlyFolderIds.remove(widget.mangaId) && mounted) {
      final link = mangaRepository.findById(widget.mangaId)?.link;
      if (link != null && link.isNotEmpty) photoOnlyFolderLinks.add(link);
      Navigator.of(context).pop();
      return;
    }
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
      _refreshAfterLoad();
    }
  }

  Future<void> _reload(int? id) async {
    if (id == null || episodeRefreshLoads.containsKey(id)) return;
    final provider = updateMangaDetailProvider(mangaId: id, isInit: false);
    ref.invalidate(provider);
    await ref.read(provider.future);
  }

  bool _isLoading = true;
  @override
  Widget build(BuildContext context) {
    final manga = ref.watch(
      getMangaDetailStreamProvider(mangaId: widget.mangaId),
    );
    return Scaffold(
      body: manga.when(
        data: (manga) {
          if (manga == null) {
            return const ProgressCenter();
          }
          final hasSourceInfo = manga.lang != null && manga.source != null;
          return StreamBuilder<List<Source>>(
            initialData: hasSourceInfo
                ? sourceRepository.getActiveByItemTypeLangName(
                    manga.itemType,
                    manga.lang!,
                    manga.source!,
                  )
                : const [],
            stream: hasSourceInfo
                ? sourceRepository.watchActiveByItemTypeLangName(
                    manga.itemType,
                    manga.lang!,
                    manga.source!,
                  )
                : const Stream.empty(),
            builder: (context, snapshot) {
              final sourceExist = snapshot.hasData && snapshot.data!.isNotEmpty;
              return RefreshIndicator(
                onRefresh: () async {
                  if (sourceExist && !_isLoading) {
                    await _reload(manga.id);
                  }
                },
                child: Stack(
                  children: [
                    MangaDetailsView(
                      manga: manga,
                      sourceExist: sourceExist,
                      checkForUpdate: (value) async {
                        if (!_isLoading) {
                          setState(() {
                            _isLoading = true;
                          });
                          if (sourceExist) {
                            await _reload(manga.id);
                          }
                          if (mounted) {
                            setState(() {
                              _isLoading = false;
                            });
                          }
                        }
                      },
                    ),
                    if (_isLoading)
                      const Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: Padding(
                          padding: EdgeInsets.only(top: ShioriSpace.s32),
                          child: Center(child: RefreshProgressIndicator()),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
        error: (Object error, StackTrace stackTrace) {
          return ErrorText(error);
        },
        loading: () {
          return const ProgressCenter();
        },
      ),
    );
  }
}
