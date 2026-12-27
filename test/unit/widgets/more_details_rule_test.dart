import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_more_details_section.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool opens({
    double? rating,
    String? sourceUrl,
    List<String> tags = const [],
    bool hasStoredSourceText = false,
  }) => moreDetailsOpens(
    rating: rating,
    sourceUrl: sourceUrl,
    tags: tags,
    hasStoredSourceText: hasStoredSourceText,
  );

  group('moreDetailsOpens', () {
    test('stays folded when nothing in it holds a value', () {
      expect(opens(), isFalse);
      expect(opens(sourceUrl: '  ', tags: ['', ' ']), isFalse);
    });

    test('opens for each value on its own, a rating of 0 included', () {
      expect(opens(rating: 0), isTrue);
      expect(opens(sourceUrl: 'mormor'), isTrue);
      expect(opens(tags: ['fredag']), isTrue);
      expect(opens(hasStoredSourceText: true), isTrue);
    });
  });

  group('moreDetailsSummary', () {
    final l10n = AppLocalizationsSv();
    String? summary({
      double? rating,
      String? sourceUrl,
      List<String> tags = const [],
    }) => moreDetailsSummary(
      l10n,
      rating: rating,
      sourceUrl: sourceUrl,
      tags: tags,
    );

    test('is absent when there is nothing to say', () {
      expect(summary(tags: ['']), isNull);
    });

    test('lists rating, the source site and the tag count', () {
      expect(
        summary(
          rating: 4.5,
          sourceUrl: 'https://www.ica.se/recept/1',
          tags: ['fredag', 'snabbt'],
        ),
        'Betyg 4,5 · ica.se · 2 taggar',
      );
    });

    test('writes a site with Swedish letters as it is read', () {
      expect(summary(sourceUrl: 'https://www.köket.se/r'), 'köket.se');
    });

    test('names a source that is not a web address only as Källa', () {
      expect(
        summary(sourceUrl: 'mormors kokbok', tags: ['a']),
        'Källa · 1 tagg',
      );
    });
  });
}
