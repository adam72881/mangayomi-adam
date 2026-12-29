import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/js_polyfills.dart';
import 'package:mangayomi/eval/lnreader/service.dart';

void main() {
  test('polyfills expose the missing web APIs and clearTimeout cancels', () async {
    final runtime = getJavascriptRuntime();
    installJsPolyfills(runtime);
    addTearDown(() {
      disposeJsPolyfills(runtime);
      runtime.dispose();
    });

    final kinds = runtime.evaluate('''
      JSON.stringify({
        clearTimeout: typeof clearTimeout,
        setInterval: typeof setInterval,
        clearInterval: typeof clearInterval,
        URL: typeof URL,
        URLSearchParams: typeof URLSearchParams,
        btoa: typeof btoa,
        atob: typeof atob,
        TextEncoder: typeof TextEncoder,
        TextDecoder: typeof TextDecoder,
        AbortController: typeof AbortController,
        fetch: typeof fetch,
        DOMParser: typeof DOMParser,
        allSettled: typeof Promise.allSettled,
        encoded: btoa("hi"),
        decoded: atob(btoa("hi")),
        query: new URL("https://example.com/a?x=1").searchParams.get("x"),
        text: new TextDecoder().decode(new TextEncoder().encode("ciao"))
      })
    ''');
    final data = jsonDecode(kinds.stringResult) as Map<String, dynamic>;
    for (final name in [
      'clearTimeout',
      'setInterval',
      'clearInterval',
      'URL',
      'URLSearchParams',
      'btoa',
      'atob',
      'TextEncoder',
      'TextDecoder',
      'AbortController',
      'fetch',
      'DOMParser',
      'allSettled',
    ]) {
      expect(data[name], 'function', reason: name);
    }
    expect(data['decoded'], 'hi');
    expect(data['query'], '1');
    expect(data['text'], 'ciao');

    runtime.evaluate('''
      globalThis.fired = false;
      const id = setTimeout(() => { globalThis.fired = true; }, 20);
      clearTimeout(id);
    ''');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final fired = runtime.evaluate('globalThis.fired');
    expect(fired.stringResult, 'false');
  });
}
