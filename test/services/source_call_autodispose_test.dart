import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/get_latest_updates.dart';
import 'package:mangayomi/services/get_popular.dart';
import 'package:mangayomi/services/isolate_cancel.dart';
import 'package:mangayomi/services/search.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';

/// Stesso schema dei provider delle sorgenti: token annullato quando il
/// provider viene eliminato. [hold] attiva la correzione.
FutureProvider<String> slowCall(
  IsolateCancelToken token, {
  required bool hold,
  Duration delay = const Duration(milliseconds: 300),
}) {
  return FutureProvider.autoDispose<String>((ref) async {
    void Function()? release;
    if (hold) {
      release = keepSourceCallAlive(ref, token);
    } else {
      ref.onDispose(token.cancel);
    }
    try {
      await Future<void>.delayed(delay);
      if (token.isCancelled) throw const IsolateCallCancelled();
      return 'ok';
    } finally {
      release?.call();
    }
  });
}

void main() {
  test(
    '140: la pagina di verifica sospende il listener ma non la richiesta',
    () async {
      final container = ProviderContainer(retry: (_, _) => null);
      addTearDown(container.dispose);
      final token = IsolateCancelToken();
      final provider = slowCall(token, hold: true);
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);
      final result = container.read(provider.future);
      await Future<void>.delayed(const Duration(milliseconds: 15));
      // Riverpod mette in pausa le schermate coperte da una route opaca.
      sub.pause();
      await container.pump();
      final annullata = token.isCancelled;
      sub.resume();
      expect(await result, 'ok');
      expect(annullata, isFalse);
    },
  );

  test(
    'prima: un provider autoDispose letto senza ascoltarlo annulla la chiamata',
    () async {
      final container = ProviderContainer(retry: (_, _) => null);
      addTearDown(container.dispose);
      final token = IsolateCancelToken();
      final result = container.read(slowCall(token, hold: false).future);
      await expectLater(result, throwsA(isA<IsolateCallCancelled>()));
      expect(token.isCancelled, isTrue);
    },
  );

  test('dopo: la chiamata letta senza ascoltarla arriva in fondo', () async {
    final container = ProviderContainer(retry: (_, _) => null);
    addTearDown(container.dispose);
    final token = IsolateCancelToken();
    expect(await container.read(slowCall(token, hold: true).future), 'ok');
    expect(token.isCancelled, isFalse);
  });

  test('dopo: finita la chiamata il provider torna eliminabile', () async {
    final container = ProviderContainer(retry: (_, _) => null);
    addTearDown(container.dispose);
    final token = IsolateCancelToken();
    final provider = slowCall(token, hold: true);
    expect(await container.read(provider.future), 'ok');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.exists(provider), isFalse);
  });

  test(
    'dopo: una schermata che osserva il provider lo annulla ancora quando esce',
    () async {
      final container = ProviderContainer(retry: (_, _) => null);
      addTearDown(container.dispose);
      final token = IsolateCancelToken();
      final provider = slowCall(token, hold: true);
      final sub = container.listen(provider, (_, _) {});
      final result = container.read(provider.future);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      sub.close();
      await expectLater(result, throwsA(isA<IsolateCallCancelled>()));
      expect(token.isCancelled, isTrue);
    },
  );

  test('dopo: ricaricare (invalidate) un provider osservato annulla ancora la chiamata', () async {
    final container = ProviderContainer(retry: (_, _) => null);
    addTearDown(container.dispose);
    final token = IsolateCancelToken();
    final provider = slowCall(token, hold: true);
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    final result = container.read(provider.future);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    container.invalidate(provider);
    await expectLater(result, throwsA(isA<IsolateCallCancelled>()));
    expect(token.isCancelled, isTrue);
  });

  test('i provider delle sorgenti usano keepSourceCallAlive', () {
    // Controllo sul sorgente: ogni provider che annulla una chiamata alla
    // sorgente quando viene eliminato deve passare da keepSourceCallAlive.
    const files = [
      'lib/services/get_detail.dart',
      'lib/services/get_popular.dart',
      'lib/services/get_latest_updates.dart',
      'lib/services/search.dart',
      'lib/services/update_manga_detail_providers.dart',
    ];
    for (final file in files) {
      final text = File(file).readAsStringSync();
      expect(
        text,
        contains('keepSourceCallAlive(ref, cancelToken)'),
        reason: file,
      );
      expect(
        text,
        isNot(contains('ref.onDispose(cancelToken.cancel)')),
        reason: file,
      );
      expect(text, contains('releaseKeepAlive()'), reason: file);
    }
    // Riferimenti ai simboli, così il test dipende dai file dei provider.
    expect([
      getDetailProvider,
      getPopularProvider,
      getLatestUpdatesProvider,
      searchProvider,
      updateMangaDetailProvider,
    ], hasLength(5));
  });
}
