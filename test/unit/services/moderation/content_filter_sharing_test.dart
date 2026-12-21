/// Malin 2026-12-21: a shared recipe is held back only for really coarse
/// words; "fan oven" and "till slut" are recipe text, not abuse.
import 'package:butlery/services/moderation/content_filter_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_support/base_unit_test.dart';

void main() {
  late ContentFilterService filter;

  setUp(() async {
    await BaseUnitTest.setupUnit();
    filter = ContentFilterService();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  bool clean(String text) =>
      filter.ensureCleanForSharing(text, fieldName: 'test').isClean;

  test('ordinary recipe words pass for a shared recipe', () {
    expect(clean('Sätt in i fan oven och grädda'), isTrue);
    expect(clean('Rör ihop till slut'), isTrue);
    expect(clean('skit i mjölet om du vill'), isTrue);
  });

  test('the same words are still blocked everywhere else', () {
    expect(filter.ensureClean('fan oven', fieldName: 'chat').isClean, isFalse);
    expect(filter.ensureClean('till slut', fieldName: 'chat').isClean, isFalse);
  });

  test('a really coarse word is blocked for a shared recipe', () {
    expect(clean('fuck'), isFalse);
  });
}
