import 'dart:io';

import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/url_import_strategy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'no network at all says so, instead of "the link could not be read"',
    () async {
      final strategy = UrlImportStrategy(
        httpClient: MockClient((_) async => http.Response('', 200)),
        dnsLookup: (_) async => throw const SocketException('no network'),
      );

      final result = await strategy.import('https://example.com/recept');

      expect(result.recipe, isNull);
      expect(result.errorCode, ImportErrorCode.network);
    },
  );

  test(
    'one unresolvable site with the network up is not "no network"',
    () async {
      final strategy = UrlImportStrategy(
        httpClient: MockClient((_) async => http.Response('', 200)),
        dnsLookup: (host) async => host == 'example.com'
            ? throw const SocketException('unknown host')
            : [InternetAddress('1.1.1.1')],
      );

      final result = await strategy.import('https://example.com/recept');

      expect(result.errorCode, isNot(ImportErrorCode.network));
    },
  );

  test('a page that answers 403 is never reported as no network', () async {
    final strategy = UrlImportStrategy(
      httpClient: MockClient((_) async => http.Response('nej', 403)),
      dnsLookup: (_) async => [InternetAddress('8.8.8.8')],
    );

    final result = await strategy.import('https://example.com/recept');

    expect(result.errorCode, isNot(ImportErrorCode.network));
  });
}
