// BUT-2689: a page in a browser inside the app is read through `PageMarkup`
// only.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/design_migration_census.dart' show stripComments;

final _ownRequests = RegExp(r'\.\s*(?:getHtml|getFavicons)\b');
final _browser = RegExp(r'\b(?:Headless)?InAppWebView\(');

const _browsers = {
  'lib/services/extraction/web_scraper.dart',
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
      if (_browser.hasMatch(code)) browsers.add(path);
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
