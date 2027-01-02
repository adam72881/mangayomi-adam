import 'dart:collection';
import 'dart:convert';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:mangayomi/eval/javascript/dom_selector.dart';
import 'package:mangayomi/eval/javascript/js_errors.dart';
import 'package:mangayomi/eval/javascript/js_advanced_api.dart';
import 'package:mangayomi/eval/javascript/js_common.dart';
import 'package:mangayomi/eval/javascript/js_polyfills.dart';
import 'package:mangayomi/eval/model/m_home_section.dart';
import 'package:mangayomi/services/diagnostics/diagnosis_log.dart';
import 'package:mangayomi/eval/http_response_extensions.dart';
import 'package:mangayomi/eval/javascript/extractors.dart';
import 'package:mangayomi/eval/javascript/http.dart';

import 'package:mangayomi/eval/javascript/preferences.dart';
import 'package:mangayomi/eval/javascript/utils.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/m_episode_page.dart';
import 'package:mangayomi/eval/model/m_forum_post.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';

import '../interface.dart';

class JsExtensionService implements ExtensionService {
  late JavascriptRuntime runtime;
  @override
  late Source source;
  bool _isInitialized = false;
  String? _currentEntry;
  String? detailCursor;
  late JsDomSelector _jsDomSelector;
  JsHttpClient? _http;

  final void Function(JavascriptRuntime)? _diagnosticBridge;

  JsExtensionService(this.source) : _diagnosticBridge = null;

  /// Istanza separata: nessun accesso al portachiavi, al browser, alle
  /// preferenze o alla libreria, anche durante il costruttore della fonte.
  JsExtensionService.forDiagnosis(
    this.source,
    void Function(JavascriptRuntime) bridge,
  ) : _diagnosticBridge = bridge;

  void _init() {
    if (_isInitialized) return;
    runtime = getJavascriptRuntime();
    final bridge = _diagnosticBridge;
    if (bridge == null) {
      _http = JsHttpClient(runtime, source: source.toMSource())..init();
    } else {
      JsHttpClient.installClientApi(runtime);
      bridge(runtime);
    }
    _jsDomSelector = JsDomSelector(runtime)..init();
    if (bridge == null) JsUtils(runtime).init();
    registerJsCommon(
      runtime,
      sourceName: source.name,
      logEnabled: bridge == null,
    );
    if (bridge == null) {
      JsVideosExtractors(runtime).init();
      JsPreferences(runtime, source).init();
    }
    // After Client and Document exist: fetch uses Client, DOMParser uses Document.
    installJsPolyfills(runtime);
    installJsAdvancedApi(
      runtime,
      source,
      currentEntry: bridge == null ? () => _currentEntry : null,
      resumeCursor: () => detailCursor,
    );
    final sourceJson = jsonEncode(source.toMSource().toJson());

    runtime.evaluate('''
class MProvider {
    get source() {
        return $sourceJson;
    }
    hasApi(name) {
        return typeof mangayomi !== "undefined" && mangayomi.has(name);
    }
    get supportsLatest() {
        throw new Error("supportsLatest not implemented");
    }
    getHeaders(url) {
        throw new Error("getHeaders not implemented");
    }
    async getPopular(page, filters) {
        throw new Error("getPopular not implemented");
    }
    async getLatestUpdates(page, filters) {
        throw new Error("getLatestUpdates not implemented");
    }
    async getEpisodes(url, page, cursor) {
        throw new Error("getEpisodes not implemented");
    }
    async getForumPosts(url, page, cursor) {
        throw new Error("getForumPosts not implemented");
    }
    getWebViewUrl(url) {
        return url;
    }
    async getHomeSections() {
        throw new Error("getHomeSections not implemented");
    }
    async getSection(id, page, filters) {
        throw new Error("getSection not implemented");
    }
    async getRelated(url) {
        throw new Error("getRelated not implemented");
    }
    async getFilterList(context) {
        throw new Error("getFilterList not implemented");
    }
    getImageHeaders(url) {
        return {};
    }
    async getThumbnail(url) {
        return null;
    }
    async getCover(url) {
        return null;
    }
    onPreferenceChanged(key, value) {
    }
    async onPreferenceAction(key) {
        return null;
    }
    refreshPreferences() {
        return this.getSourcePreferences();
    }
    async search(query, page, filters) {
        throw new Error("search not implemented");
    }
    async getDetail(url) {
        throw new Error("getDetail not implemented");
    }
    async getPageList() {
        throw new Error("getPageList not implemented");
    }
    async getVideoList(url) {
        throw new Error("getVideoList not implemented");
    }
    async getHtmlContent(name, url) {
        throw new Error("getHtmlContent not implemented");
    }
    async cleanHtmlContent(html) {
        throw new Error("cleanHtmlContent not implemented");
    }
    getFilterList() {
        throw new Error("getFilterList not implemented");
    }
    getSourcePreferences() {
        throw new Error("getSourcePreferences not implemented");
    }
    supportsLogin() {
        return false;
    }
    getLoginFields() {
        return [];
    }
    async login(fields) {
        throw new Error("login not implemented");
    }
    async logout() {
    }
}
async function jsonStringify(fn) {
    return JSON.stringify(await fn());
}
''');
    // evaluate() reports a failure by returning a result with isError set; it
    // does not throw. Ignoring that meant a source which failed to evaluate
    // still set _isInitialized, so `extention` was never created and every
    // later call answered its default. That is what "Video list is empty"
    // was: not an empty list from the source, but a source that never loaded.
    // See #873.
    try {
      _throwIfError(
        runtime.evaluate('''${source.sourceCode}
var extention = new DefaultExtension();
void 0;
'''),
        'loading the source',
      );
      _isInitialized = true;
    } catch (_) {
      // Un errore in una diagnosi non deve chiudere le richieste di altre istanze.
      if (bridge != null) _releaseRuntime();
      rethrow;
    }
  }

  @override
  void dispose() {
    if (!_isInitialized) return;
    _isInitialized = false;
    _releaseRuntime();
  }

  void _releaseRuntime() {
    // Mark dead before cancelling HTTP. Cancelled requests complete as
    // microtasks and must not invoke resolve/reject on a freed context.
    runtime.markDead();
    // Solo le richieste di questo motore: nello stesso isolate un altro
    // può essere aperto, per esempio per leggere le preferenze iniziali.
    _http?.dispose();
    _http = null;
    _jsDomSelector.dispose();
    disposeJsPolyfills(runtime);
    runtime.dispose();
  }

  @override
  Map<String, String> getHeaders() {
    return _extensionCall<Map>(
      'getHeaders(${jsonEncode(source.baseUrl ?? '')})',
      {},
    ).toMapStringString!;
  }

  @override
  bool get supportsLatest {
    return _extensionCall<bool>('supportsLatest', true);
  }

  @override
  String get sourceBaseUrl {
    return source.baseUrl!;
  }

  @override
  Future<MPages> getPopular(
    int page, {
    List<dynamic> filters = const [],
  }) async {
    return MPages.fromJson(
      await _extensionCallAsync(
        'getPopular($page,${jsonEncode(filterValuesListToJson(filters))})',
      ),
    );
  }

  @override
  Future<MPages> getLatestUpdates(
    int page, {
    List<dynamic> filters = const [],
  }) async {
    return MPages.fromJson(
      await _extensionCallAsync(
        'getLatestUpdates($page,${jsonEncode(filterValuesListToJson(filters))})',
      ),
    );
  }

  @override
  Future<MEpisodePage?> getEpisodes(
    String url,
    int page,
    String? cursor,
  ) async {
    _currentEntry = url;
    _init();
    // Sources that never overrode the base method must not pay for a call.
    final custom = runtime.evaluate(
      'extention.getEpisodes !== MProvider.prototype.getEpisodes',
    );
    if (custom.stringResult != 'true') return null;
    try {
      final raw = await _extensionCallAsync<dynamic>(
        'getEpisodes(${jsonEncode(url)},$page,${jsonEncode(cursor)})',
      );
      if (raw is Map) {
        return MEpisodePage.fromJson(Map<String, dynamic>.from(raw));
      }
    } catch (error) {
      if (isNotImplementedError(error.toString())) return null;
      rethrow;
    }
    return null;
  }

  @override
  bool supportsForumPosts() {
    _init();
    final custom = runtime.evaluate(
      'typeof extention.getForumPosts === "function" && extention.getForumPosts !== MProvider.prototype.getForumPosts',
    );
    return custom.stringResult == 'true';
  }

  @override
  Future<MForumPage?> getForumPosts(
    String url,
    int page,
    String? cursor,
  ) async {
    _init();
    final custom = runtime.evaluate(
      'typeof extention.getForumPosts === "function" && extention.getForumPosts !== MProvider.prototype.getForumPosts',
    );
    if (custom.stringResult != 'true') return null;
    try {
      final raw = await _extensionCallAsync<dynamic>(
        'getForumPosts(${jsonEncode(url)},$page,${jsonEncode(cursor)})',
      );
      if (raw is Map) {
        return MForumPage.fromJson(Map<String, dynamic>.from(raw));
      }
    } catch (error) {
      if (isNotImplementedError(error.toString())) return null;
      rethrow;
    }
    return null;
  }

  @override
  Future<List<MHomeSection>?> getHomeSections() async {
    _init();
    final custom = runtime.evaluate(
      'extention.getHomeSections !== MProvider.prototype.getHomeSections',
    );
    if (custom.stringResult != 'true') return null;
    final raw = await _extensionCallAsync<dynamic>('getHomeSections()');
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) MHomeSection.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  @override
  Future<MHomeSection?> getSection(
    String id,
    int page, {
    List<dynamic> filters = const [],
  }) async {
    _init();
    final custom = runtime.evaluate(
      'extention.getSection !== MProvider.prototype.getSection',
    );
    if (custom.stringResult != 'true') return null;
    final raw = await _extensionCallAsync<dynamic>(
      'getSection(${jsonEncode(id)},$page,${jsonEncode(filterValuesListToJson(filters))})',
    );
    if (raw is Map) {
      return MHomeSection.fromJson(Map<String, dynamic>.from(raw));
    }
    return null;
  }

  Future<String?> generatedThumbnail(String url) async {
    _init();
    final custom = runtime.evaluate(
      'extention.getThumbnail !== MProvider.prototype.getThumbnail',
    );
    if (custom.stringResult != 'true') return null;
    try {
      final raw = await _extensionCallAsync<dynamic>(
        'getThumbnail(${jsonEncode(url)})',
      );
      final text = raw?.toString().trim() ?? '';
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }

  Future<String?> browseCover(String url) async {
    final cover = await generatedCover(url);
    // Non aprire una discussione con tutti i suoi album per riempire una miniatura.
    if (cover != null || supportsForumPosts()) return cover;
    return (await getDetail(url)).imageUrl;
  }

  Future<String?> generatedCover(String url) async {
    _init();
    final custom = runtime.evaluate(
      'extention.getCover !== MProvider.prototype.getCover',
    );
    if (custom.stringResult != 'true') return null;
    try {
      final raw = await _extensionCallAsync<dynamic>(
        'getCover(${jsonEncode(url)})',
      );
      final text = raw?.toString().trim() ?? '';
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }

  @override
  Map<String, String> getImageHeaders(String url) {
    try {
      return _extensionCall<Map>(
        'getImageHeaders(${jsonEncode(url)})',
        {},
      ).toMapStringString!;
    } catch (_) {
      return const {};
    }
  }

  Future<void> notifyPreferenceChanged(String key, Object? value) async {
    try {
      await _extensionCallAsync<dynamic>(
        'onPreferenceChanged(${jsonEncode(key)},${jsonEncode(value)})',
      );
    } catch (_) {}
  }

  Future<Object?> runPreferenceAction(String key) async {
    _init();
    final evaluated = await runtime.evaluateAsync(
      'jsonStringify(async () => { const value = await extention.onPreferenceAction(${jsonEncode(key)}); return value === undefined ? null : value; })',
    );
    _throwIfError(evaluated, 'onPreferenceAction');
    final promised = await runtime.handlePromise(evaluated);
    _throwIfError(promised, 'onPreferenceAction');
    final text = promised.stringResult.trim();
    if (text.isEmpty || text == 'null') return null;
    return jsonDecode(text);
  }

  List<SourcePreference> refreshPreferences() {
    _init();
    final custom = runtime.evaluate(
      'extention.refreshPreferences !== MProvider.prototype.refreshPreferences',
    );
    if (custom.stringResult == 'true') {
      return _extensionCall(
        'refreshPreferences()',
        [],
      ).map((e) => SourcePreference.fromJson(e)..sourceId = source.id).toList();
    }
    return getSourcePreferences();
  }

  @override
  String getWebViewUrl(String url) {
    try {
      return _extensionCall<String>('getWebViewUrl(${jsonEncode(url)})', url);
    } catch (_) {
      return url;
    }
  }

  @override
  Future<MPages> search(String query, int page, List<dynamic> filters) async {
    return MPages.fromJson(
      await _extensionCallAsync(
        'search(${jsonEncode(query)},$page,${jsonEncode(filterValuesListToJson(filters))})',
      ),
    );
  }

  @override
  Future<MManga> getDetail(String url) async {
    _currentEntry = url;
    return MManga.fromJson(
      await _extensionCallAsync('getDetail(${jsonEncode(url)})'),
    );
  }

  @override
  Future<List<PageUrl>> getPageList(String url) async {
    final pages = LinkedHashSet<PageUrl>(
      equals: (a, b) => a.url == b.url,
      hashCode: (p) => p.url.hashCode,
    );

    for (final e in await _extensionCallAsync<List>(
      'getPageList(${jsonEncode(url)})',
    )) {
      if (e != null) {
        final page = e is String
            ? PageUrl(e.trim())
            : PageUrl.fromJson((e as Map).toMapStringDynamic!);
        pages.add(page);
      }
    }

    return pages.toList();
  }

  @override
  Future<List<Video>> getVideoList(String url) async {
    final videos = LinkedHashSet<Video>(
      equals: (a, b) => a.url == b.url && a.originalUrl == b.originalUrl,
      hashCode: (v) => Object.hash(v.url, v.originalUrl),
    );

    for (final element in await _extensionCallAsync<List>(
      'getVideoList(${jsonEncode(url)})',
    )) {
      if (element['url'] != null && element['originalUrl'] != null) {
        videos.add(Video.fromJson(element));
      }
    }
    return videos.toList();
  }

  @override
  Future<String> getHtmlContent(String name, String url) async {
    _init();
    final res = (await runtime.handlePromise(
      await runtime.evaluateAsync(
        'jsonStringify(() => extention.getHtmlContent(${jsonEncode(name)}, ${jsonEncode(url)}))',
      ),
    )).stringResult;
    return res;
  }

  @override
  Future<String> cleanHtmlContent(String html) async {
    _init();
    final res = (await runtime.handlePromise(
      await runtime.evaluateAsync(
        'jsonStringify(() => extention.cleanHtmlContent(${jsonEncode(html)}))',
      ),
    )).stringResult;
    return res;
  }

  @override
  FilterList getFilterList() {
    List<dynamic> list;

    try {
      list = fromJsonFilterValuesToList(_extensionCall('getFilterList()', []));
    } catch (_) {
      list = [];
    }

    return FilterList(list);
  }

  Future<FilterList> getFilterListAsync({Map<String, dynamic>? context}) async {
    _init();
    final custom = runtime.evaluate(
      'typeof extention.getFilterList === "function" && extention.getFilterList !== MProvider.prototype.getFilterList',
    );
    if (custom.stringResult != 'true') return FilterList([]);
    final filters = context?['filters'];
    final payload = {
      'filters': filters is List
          ? filterValuesListToJson(filters)
          : filters ?? const [],
    };
    try {
      final raw = await _extensionCallAsync<dynamic>(
        'getFilterList(${jsonEncode(payload)})',
      );
      if (raw == null) return FilterList([]);
      if (raw is! List) {
        throw const FormatException(
          'La fonte non ha restituito un elenco di filtri.',
        );
      }
      return FilterList(fromJsonFilterValuesToList(raw));
    } catch (error) {
      if (isNotImplementedError(error.toString())) return FilterList([]);
      // Non richiamare il metodo in modo sincrono dopo un errore o un annullamento.
      rethrow;
    }
  }

  @override
  Future<List<MManga>> getRelated(String url) async {
    _init();
    final custom = runtime.evaluate(
      'extention.getRelated !== MProvider.prototype.getRelated',
    );
    if (custom.stringResult != 'true') return const [];
    try {
      final raw = await _extensionCallAsync<dynamic>(
        'getRelated(${jsonEncode(url)})',
      );
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map) MManga.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  bool supportsLogin() {
    try {
      return _extensionCall<bool>('supportsLogin()', false);
    } catch (_) {
      return false;
    }
  }

  @override
  List<Map<String, String>> loginFields() {
    try {
      final raw = _extensionCall<List>('getLoginFields()', const []);
      return [
        for (final field in raw)
          if (field is Map)
            field.map((key, value) => MapEntry('$key', '$value')),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<Map<String, dynamic>> login(Map<String, String> fields) async {
    final result = await _extensionCallAsync<dynamic>(
      'login(${jsonEncode(fields)})',
    );
    if (result is Map) {
      return result.map((key, value) => MapEntry('$key', value));
    }
    return const {};
  }

  @override
  Future<void> logout() async {
    try {
      await _extensionCallAsync<dynamic>('logout()');
    } catch (_) {}
  }

  @override
  List<SourcePreference> getSourcePreferences() {
    return _extensionCall(
      'getSourcePreferences()',
      [],
    ).map((e) => SourcePreference.fromJson(e)..sourceId = source.id).toList();
  }

  T _extensionCall<T>(String call, T def) {
    _init();

    final res = runtime.evaluate('JSON.stringify(extention.$call)');
    if (res.isError) {
      // A source that simply does not implement an optional method is not a
      // failure, and falling back is the whole point of `def`. Anything else
      // is a real error and used to arrive as a JSON parse failure, or as
      // silence when def was non-null.
      if (_isNotImplemented(res) && def != null) return def;
      _throwIfError(res, call);
    }

    try {
      return jsonDecode(res.stringResult) as T;
    } catch (_) {
      if (def != null) return def;
      rethrow;
    }
  }

  Future<T> _extensionCallAsync<T>(String call) async {
    _init();

    final evaluated = await runtime.evaluateAsync(
      'jsonStringify(() => extention.$call)',
    );
    _throwIfError(evaluated, call);

    final promised = await runtime.handlePromise(evaluated);
    _throwIfError(promised, call);

    return jsonDecode(promised.stringResult) as T;
  }

  /// Turns a failed evaluation into an error that says what the source
  /// actually reported.
  ///
  /// Without this the message reaching the reader is either nothing at all or
  /// a JSON parse failure, neither of which says which source broke or why.
  void _throwIfError(JsEvalResult result, String what) {
    if (!result.isError) return;
    final location = parseJsErrorLocation(result.stringResult);
    if (_diagnosticBridge == null) {
      recordDiagnosis(
        kind: 'js-error',
        sourceName: source.name,
        functionName: location.functionName ?? what,
        line: location.line,
        message: result.stringResult,
      );
    }
    throw Exception(
      jsExtensionErrorMessage(
        sourceName: source.name ?? 'unknown',
        whileDoing: what,
        reported: result.stringResult,
      ),
    );
  }

  /// Whether this is the base class saying the source does not implement
  /// something, rather than the source going wrong.
  bool _isNotImplemented(JsEvalResult result) =>
      isNotImplementedError(result.stringResult);
}
