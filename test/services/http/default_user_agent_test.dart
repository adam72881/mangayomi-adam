import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/utils/constant.dart';

void main() {
  group('default extension user agent', () {
    test('146: una richiesta anonima su iOS si presenta come iPhone', () {
      final predefinito = sourceDefaultUserAgent(null, isIOS: false);
      expect(predefinito, contains('Android'));
      expect(defaultIosUserAgent, contains('iPhone'));
      expect(defaultIosUserAgent, isNot(contains('Android')));
      for (final impostazione in [null, predefinito, '"$predefinito"']) {
        expect(
          sourceDefaultUserAgent(impostazione, isIOS: true),
          defaultIosUserAgent,
        );
      }
      expect(sourceDefaultUserAgent('Personale', isIOS: true), 'Personale');
      final richiesta = http.Request('GET', Uri.https('fonte.test', '/'));
      applyStoredRequestHeaders(
        richiesta,
        cookieHeaders: const {},
        userAgent: null,
        fallbackUserAgent: sourceDefaultUserAgent(predefinito, isIOS: true),
        useDefaultUserAgent: true,
      );
      expect(richiesta.headers['User-Agent'], defaultIosUserAgent);
    });

    test(
      '144: un valore generico o non pertinente non sostituisce la fonte',
      () {
        String? inviato(String salvato, {String? agente, String? esplicito}) {
          final richiesta = http.Request(
            'GET',
            Uri.https('fonte.test', '/catalogo'),
          )..headers['User-Agent'] = 'Estensione';
          if (esplicito != null) richiesta.headers['Cookie'] = esplicito;
          applyStoredRequestHeaders(
            richiesta,
            cookieHeaders: {HttpHeaders.cookieHeader: salvato},
            userAgent: agente,
            fallbackUserAgent: 'Generico',
            useDefaultUserAgent: true,
          );
          return richiesta.headers[HttpHeaders.userAgentHeader];
        }

        const dato = 'cf_clearance=esempio';
        expect(inviato(dato), 'Estensione');
        expect(inviato(dato, agente: '   '), 'Estensione');
        expect(inviato('non_$dato', agente: 'Browser'), 'Estensione');
        expect(inviato('cf_clearance=', agente: 'Browser'), 'Estensione');
        expect(
          inviato(dato, agente: 'Browser', esplicito: 'cf_clearance=diverso'),
          'Estensione',
        );
        expect(inviato(dato, agente: 'Browser'), 'Browser');
        expect(
          inviato(dato, agente: 'Browser', esplicito: 'lang=it'),
          'Browser',
        );

        final senza = http.Request('GET', Uri.https('fonte.test', '/catalogo'));
        applyStoredRequestHeaders(
          senza,
          cookieHeaders: const {},
          userAgent: null,
          fallbackUserAgent: 'Generico',
          useDefaultUserAgent: true,
        );
        expect(senza.headers['User-Agent'], 'Generico');
      },
    );

    test('is added even when the site has no saved cookie', () {
      final request = http.Request(
        'GET',
        Uri.parse('https://source.example/popular'),
      );

      applyStoredRequestHeaders(
        request,
        cookieHeaders: const {},
        userAgent: 'Mangayomi browser',
        useDefaultUserAgent: true,
      );

      expect(request.headers[HttpHeaders.userAgentHeader], 'Mangayomi browser');
    });

    test('repairs a user agent previously saved with JSON quotes', () {
      final request = http.Request(
        'GET',
        Uri.parse('https://source.example/popular'),
      );

      applyStoredRequestHeaders(
        request,
        cookieHeaders: const {},
        userAgent: '"Mozilla/5.0 (X11; Linux x86_64)"',
        useDefaultUserAgent: true,
      );

      expect(
        request.headers[HttpHeaders.userAgentHeader],
        'Mozilla/5.0 (X11; Linux x86_64)',
      );
    });

    test('preserves a source-specific user agent', () {
      final request = http.Request(
        'GET',
        Uri.parse('https://source.example/video'),
      )..headers['User-Agent'] = 'Source-specific browser';

      applyStoredRequestHeaders(
        request,
        cookieHeaders: const {},
        userAgent: 'Mangayomi browser',
        useDefaultUserAgent: true,
      );

      expect(request.headers['User-Agent'], 'Source-specific browser');
      expect(request.headers, hasLength(1));
    });

    test('does not add an empty configured value', () {
      final request = http.Request(
        'GET',
        Uri.parse('https://source.example/popular'),
      );

      applyStoredRequestHeaders(
        request,
        cookieHeaders: const {},
        userAgent: '  ',
        useDefaultUserAgent: true,
      );

      expect(request.headers, isEmpty);
    });

    test('does not affect non-source traffic without a matching cookie', () {
      final request = http.Request(
        'GET',
        Uri.parse('https://api.example/account'),
      );

      applyStoredRequestHeaders(
        request,
        cookieHeaders: const {},
        userAgent: 'Mangayomi browser',
        useDefaultUserAgent: false,
      );

      expect(request.headers, isEmpty);
    });

    test('keeps cookie and matching user agent together', () {
      final request = http.Request(
        'GET',
        Uri.parse('https://source.example/popular'),
      );

      applyStoredRequestHeaders(
        request,
        cookieHeaders: const {HttpHeaders.cookieHeader: 'clearance=token'},
        userAgent: 'Matching browser',
        useDefaultUserAgent: false,
      );

      expect(request.headers[HttpHeaders.cookieHeader], 'clearance=token');
      expect(request.headers[HttpHeaders.userAgentHeader], 'Matching browser');
    });

    test('adds a saved clearance to a source that sends its own cookies', () {
      final request = http.Request(
        'GET',
        Uri.parse('https://source.example/popular'),
      )..headers[HttpHeaders.cookieHeader] = 'session=abc';

      applyStoredRequestHeaders(
        request,
        cookieHeaders: const {
          HttpHeaders.cookieHeader: 'cf_clearance=token; session=ignored',
        },
        userAgent: 'Matching browser',
        useDefaultUserAgent: false,
      );

      expect(
        request.headers[HttpHeaders.cookieHeader],
        'session=abc; cf_clearance=token',
      );
    });

    test('treats a quoted whitespace value as empty', () {
      final request = http.Request(
        'GET',
        Uri.parse('https://source.example/popular'),
      );

      applyStoredRequestHeaders(
        request,
        cookieHeaders: const {},
        userAgent: '"   "',
        useDefaultUserAgent: true,
      );

      expect(request.headers, isEmpty);
    });
  });
}
