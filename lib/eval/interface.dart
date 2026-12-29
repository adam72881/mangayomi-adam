import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';

import 'model/filter.dart';
import 'model/m_episode_page.dart';
import 'model/m_forum_post.dart';
import 'model/m_home_section.dart';
import 'model/m_manga.dart';
import 'model/m_pages.dart';
import 'model/source_preference.dart';

abstract class ExtensionService {
  late Source source;

  ExtensionService(this.source);

  String get sourceBaseUrl;
  bool get supportsLatest;

  void dispose();

  Map<String, String> getHeaders();

  Future<MPages> getPopular(int page, {List<dynamic> filters = const []});

  Future<MPages> getLatestUpdates(int page, {List<dynamic> filters = const []});

  /// Optional progressive episode list. Null means the source uses [getDetail].
  Future<MEpisodePage?> getEpisodes(
    String url,
    int page,
    String? cursor,
  ) async => null;

  /// True when this source implements [getForumPosts].
  bool supportsForumPosts() => false;

  /// Optional forum posts. Null means the source has no discussion.
  Future<MForumPage?> getForumPosts(
    String url,
    int page,
    String? cursor,
  ) async => null;

  /// Optional page the in-app web view should open for [url].
  String getWebViewUrl(String url) => url;

  /// Optional home rows. Null means the source uses Popular and Latest.
  Future<List<MHomeSection>?> getHomeSections() async => null;

  /// Optional page of one home row.
  Future<MHomeSection?> getSection(
    String id,
    int page, {
    List<dynamic> filters = const [],
  }) async => null;

  /// Optional related titles for one entry. Empty when the source has none.
  Future<List<MManga>> getRelated(String url) async => const [];

  /// Optional headers for one image URL.
  Map<String, String> getImageHeaders(String url) => const {};

  Future<MPages> search(String query, int page, List<dynamic> filters);

  Future<MManga> getDetail(String url);

  Future<List<PageUrl>> getPageList(String url);

  Future<List<Video>> getVideoList(String url);

  Future<String> getHtmlContent(String name, String url);

  Future<String> cleanHtmlContent(String html);

  FilterList getFilterList();

  List<SourcePreference> getSourcePreferences();

  /// Optional. Sources that do not implement login return false.
  bool supportsLogin() => false;

  /// Optional form fields for [login]. Empty when login is unsupported.
  List<Map<String, String>> loginFields() => const [];

  /// Optional. Performs the site login and returns cookies, headers, or tokens.
  Future<Map<String, dynamic>> login(Map<String, String> fields) async =>
      const {};

  /// Optional. Clears extension-side login state.
  Future<void> logout() async {}
}
