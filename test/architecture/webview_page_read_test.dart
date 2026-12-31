// BUT-2689: a page in a browser inside the app is read through `PageMarkup`
// only.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/design_migration_census.dart' show stripComments;

final _ownRequests = RegExp(r'\.\s*(?:getHtml|getFavicons)\b');
final _browser = RegExp(r'\b(?:Headless)?InAppWebView\(');

const _browsers = {
  'lib/services/extraction/web_scraper.dart',
  'lib/services/extraction/web_page_loading.dart',
  'lib/widgets/recipe/original_web_page.dart',
};

void main() {
  test('pages are read through PageMarkup, in the browsers known here', () {
    final offenders = <String>[];
    final browsers = <String>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      final code = stripComments(entity.readAsStringSync());
      if (_ownRequests.hasMatch(code)) offenders.add(path);
      if (!_browser.hasMatch(code)) continue;
      browsers.add(path);
      expect(_browser.allMatches(code), hasLength(1), reason: path);
      expect(code, contains('useShouldOverrideUrlLoading: true'), reason: path);
      expect(code, contains('shouldOverrideUrlLoading:'), reason: path);
      if (path == 'lib/services/extraction/web_page_loading.dart') {
        expect(code, contains("part of 'web_scraper.dart';"));
        expect(code, contains('_judge(action, hosts)'));
        expect(code, contains('PublicHosts('));
      }
    }
    expect(offenders, isEmpty, reason: 'Use PageMarkup.read.');
    expect(
      browsers,
      _browsers,
      reason:
          'A new browser needs shouldOverrideUrlLoading that judges its steps '
          '(PublicHosts or OriginalPageSteps), then its row here.',
    );
  });
}
