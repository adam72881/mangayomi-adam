import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/model/m_home_section.dart';
import 'package:mangayomi/services/data_image.dart';
import 'package:mangayomi/services/extension_cache.dart';
import 'package:mangayomi/services/webview_session_store.dart';

void main() {
  test('extension cache expires and stays inside its size cap', () {
    final cache = ExtensionCache(maxEntries: 2, maxBytes: 40);
    cache.set(1, 'a', 'one', ttl: const Duration(milliseconds: 1));
    cache.set(1, 'b', 'two');
    cache.set(1, 'c', 'three');
    expect(cache.get(1, 'a'), isNull);
    expect(cache.get(2, 'b'), isNull);
    cache.clear(1);
    expect(cache.get(1, 'c'), isNull);
  });

  test('home sections keep layout and items', () {
    final section = MHomeSection.fromJson({
      'id': 'top',
      'title': 'In evidenza',
      'layout': 'carousel',
      'items': [
        {'name': 'Titolo', 'link': '/t'},
      ],
    });
    expect(section.layout, 'carousel');
    expect(section.items.single.name, 'Titolo');
  });

  test('data image covers decode and other urls do not', () {
    expect(decodeDataImage('https://example.com/a.jpg'), isNull);
    final bytes = decodeDataImage('data:image/png;base64,aGk=');
    expect(bytes, isNotNull);
    expect(String.fromCharCodes(bytes!), 'hi');
  });

  test('webview sessions stay separate per source', () {
    final store = WebViewSessionStore();
    store.save(1, {'sid': 'one'});
    store.save(2, {'sid': 'two'});
    expect(store.cookiesFor(1)['sid'], 'one');
    expect(store.cookiesFor(2)['sid'], 'two');
    store.clear(1);
    expect(store.cookiesFor(1), isEmpty);
  });
}
