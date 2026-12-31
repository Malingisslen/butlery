/// Unit tests for IngredientPreprocessor - raw ingredient text preprocessing
///
/// Tests Phase 0.9 preprocessing pipeline including:
/// - Bullet/list marker removal
/// - Approximation word removal (ca, cirka, drygt)
/// - Range normalization to midpoint
/// - Instruction phrase removal (till formen)
/// - Parentheses removal
/// - PreprocessingResult flag correctness
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/utils/text/ingredient_preprocessor.dart';

void main() {
  group('IngredientPreprocessor', () {
    group('bullet removal', () {
      test('should remove bullet character', () {
        final result = IngredientPreprocessor.preprocess('\u2022 2 dl mjölk');
        expect(result.cleaned, '2 dl mjölk');
        expect(result.hadBullet, isTrue);
      });

      test('should remove middle dot bullet', () {
        expect(
          IngredientPreprocessor.preprocess('· 2 msk socker').cleaned,
          '2 msk socker',
        );
      });

      test('should remove dash bullet', () {
        final result = IngredientPreprocessor.preprocess('- 3 ägg');
        expect(result.cleaned, '3 ägg');
        expect(result.hadBullet, isTrue);
      });

      test('should remove asterisk bullet', () {
        final result = IngredientPreprocessor.preprocess('* 1 dl socker');
        expect(result.cleaned, '1 dl socker');
        expect(result.hadBullet, isTrue);
      });

      test('should remove numbered list marker', () {
        final result = IngredientPreprocessor.preprocess('1. 2 dl mjölk');
        expect(result.cleaned, '2 dl mjölk');
        expect(result.hadBullet, isTrue);
      });

      test('should remove numbered list marker with parenthesis', () {
        final result = IngredientPreprocessor.preprocess('2) 100 g smör');
        expect(result.cleaned, '100 g smör');
        expect(result.hadBullet, isTrue);
      });

      test('a decimal point is not the number of a row', () {
        expect(
          IngredientPreprocessor.preprocess('1.5 dl socker').cleaned,
          '1.5 dl socker',
        );
        expect(
          IngredientPreprocessor.preprocess('2. 3 dl mjölk').cleaned,
          '3 dl mjölk',
        );
        expect(IngredientPreprocessor.preprocess('1.mjölk').cleaned, 'mjölk');
      });

      test('should not set hadBullet when no bullet present', () {
        final result = IngredientPreprocessor.preprocess('2 dl mjölk');
        expect(result.cleaned, '2 dl mjölk');
        expect(result.hadBullet, isFalse);
      });
    });

    group('approximation removal', () {
      test('should remove ca', () {
        final result = IngredientPreprocessor.preprocess('ca 3 dl mjölk');
        expect(result.cleaned, '3 dl mjölk');
        expect(result.hadApproximation, isTrue);
      });

      // BUT-1715: the dotted form takes the period with it. A trailing `\b`
      // cannot follow a '.', so `\bca\.\b` never matched and the bare "ca"
      // alternative ran first, orphaning the period into ". 3 dl mjölk" — a
      // leading period the quantity parser then had to read past.
      test('should remove ca. with its period', () {
        final result = IngredientPreprocessor.preprocess('ca. 3 dl mjölk');
        expect(result.hadApproximation, isTrue);
        expect(result.cleaned, '3 dl mjölk');
      });

      test('should remove cirka. with its period', () {
        final result = IngredientPreprocessor.preprocess('cirka. 2 dl grädde');
        expect(result.hadApproximation, isTrue);
        expect(result.cleaned, '2 dl grädde');
      });

      test('should remove ungefär. with its period', () {
        final result = IngredientPreprocessor.preprocess('ungefär. 500 g ris');
        expect(result.hadApproximation, isTrue);
        expect(result.cleaned, '500 g ris');
      });

      // BUT-1715 review: the first version of the two-sided boundary was
      // NARROWER than the ASCII `\b` it replaced. `\bca\.\b` did match
      // "ca.3" (a period followed by a word character is an ASCII boundary),
      // while a trailing Swedish lookahead refuses it because '3' is in the
      // letter class — so the bare "ca" alternative fired and orphaned the
      // period all over again, on the exact defect this ticket set out to
      // remove. A dotted form is bounded on its left side only.
      test('should remove ca. when the digit is glued to the period', () {
        final result = IngredientPreprocessor.preprocess('ca.3 dl mjölk');
        expect(result.hadApproximation, isTrue);
        expect(result.cleaned, '3 dl mjölk');
      });

      test('should remove ev. when the digit is glued to the period', () {
        final result = IngredientPreprocessor.preprocess('ev.1 dl grädde');
        expect(result.cleaned, '1 dl grädde');
        expect(result.hadOptionalMarker, isTrue);
      });

      test('a left boundary still guards the dotted form', () {
        // The fixture MUST actually contain "ca" or the test cannot fail:
        // "tapioca." ends in the literal "ca." the pattern looks for, and only
        // the left lookbehind stops it matching there. (An earlier version used
        // "paprika.", which has no "ca" in it at all, so it passed with the
        // boundary deleted.)
        final result = IngredientPreprocessor.preprocess('tapioca. 2 st');
        expect(result.cleaned, startsWith('tapioca'));
        expect(result.hadApproximation, isFalse);
      });

      test('should still remove a bare form mid-line', () {
        // The dotted-form fix must not cost the bare form its reach: "ca" is
        // routinely written after the ingredient, not before it.
        final result = IngredientPreprocessor.preprocess('mjölk ca 3 dl');
        expect(result.cleaned, 'mjölk 3 dl');
        expect(result.hadApproximation, isTrue);
      });

      test('should not match ca inside a longer Swedish word', () {
        // Same rule as above: the fixture has to contain "ca". "pecannötter"
        // and "focaccia" do; "kanel"/"kakao" (used here before) do not, so
        // they could never have exercised the two-sided boundary.
        expect(
          IngredientPreprocessor.preprocess('2 dl pecannötter').cleaned,
          '2 dl pecannötter',
        );
        expect(
          IngredientPreprocessor.preprocess('1 st focaccia').cleaned,
          '1 st focaccia',
        );
        expect(
          IngredientPreprocessor.preprocess(
            '2 dl pecannötter',
          ).hadApproximation,
          isFalse,
        );
      });

      test('should remove cirka', () {
        final result = IngredientPreprocessor.preprocess('cirka 200 g smör');
        expect(result.cleaned, '200 g smör');
        expect(result.hadApproximation, isTrue);
      });

      test('should remove drygt', () {
        final result = IngredientPreprocessor.preprocess('drygt 1 dl grädde');
        expect(result.cleaned, '1 dl grädde');
        expect(result.hadApproximation, isTrue);
      });

      test('should remove knappt', () {
        final result = IngredientPreprocessor.preprocess('knappt 2 dl vatten');
        expect(result.cleaned, '2 dl vatten');
        expect(result.hadApproximation, isTrue);
      });

      test('should remove ungefär', () {
        final result = IngredientPreprocessor.preprocess(
          'ungefär 500 g potatis',
        );
        expect(result.cleaned, '500 g potatis');
        expect(result.hadApproximation, isTrue);
      });

      test('should not set hadApproximation when none present', () {
        final result = IngredientPreprocessor.preprocess('3 dl mjölk');
        expect(result.cleaned, '3 dl mjölk');
        expect(result.hadApproximation, isFalse);
      });
    });

    group('range normalization', () {
      test('should normalize integer range to the midpoint', () {
        final result = IngredientPreprocessor.preprocess('3-5 dl grädde');
        expect(result.cleaned, '4 dl grädde');
        expect(result.hadRange, isTrue);
      });

      test('should normalize close range to the midpoint', () {
        final result = IngredientPreprocessor.preprocess('2-3 msk socker');
        expect(result.cleaned, '2.5 msk socker');
        expect(result.hadRange, isTrue);
      });

      test('should not set hadRange when no range present', () {
        final result = IngredientPreprocessor.preprocess('3 dl mjölk');
        expect(result.cleaned, '3 dl mjölk');
        expect(result.hadRange, isFalse);
      });
    });

    group('instruction phrase removal', () {
      test(
        'a later allergen or alternative survives an instruction phrase',
        () {
          for (final separator in ['+', 'och', 'eller', '&', '/']) {
            final result = IngredientPreprocessor.preprocess(
              'ägg till pensling $separator sesamfrön',
            );
            expect(result.cleaned, 'ägg $separator sesamfrön');
            expect(result.hadInstruction, isTrue);
          }
          expect(
            IngredientPreprocessor.preprocess(
              'olja till stekning (eller smör)',
            ).substitutes,
            contains('smör'),
          );
        },
      );

      test(
        'milk for porridge keeps any extra ingredient after the purpose',
        () {
          final row = IngredientPreprocessor.preprocess(
            'mjölk till gröten + nötter',
          );
          expect(row.cleaned, 'mjölk + nötter');
          expect(row.hadInstruction, isTrue);
          expect(
            IngredientPreprocessor.preprocess(
              'mjölk till grötens topping',
            ).cleaned,
            'mjölk till grötens topping',
          );
        },
      );

      test('only further purposes are removed from an alternative', () {
        for (final separator in ['eller', 'och', '/']) {
          final row = IngredientPreprocessor.preprocess(
            'olja till stekning $separator fritering eller jordnötsolja',
          );
          expect(row.cleaned, 'olja eller jordnötsolja');
        }
      });

      test('should remove "till formen" instruction', () {
        final result = IngredientPreprocessor.preprocess('smör till formen');
        expect(result.cleaned, 'smör');
        expect(result.hadInstruction, isTrue);
      });

      test('should remove "till stekning" instruction', () {
        final result = IngredientPreprocessor.preprocess('olja till stekning');
        expect(result.cleaned, 'olja');
        expect(result.hadInstruction, isTrue);
      });

      test('should not set hadInstruction when no instruction present', () {
        final result = IngredientPreprocessor.preprocess('2 dl mjölk');
        expect(result.cleaned, '2 dl mjölk');
        expect(result.hadInstruction, isFalse);
      });
    });

    group('parentheses removal', () {
      test('should remove parenthetical content', () {
        final result = IngredientPreprocessor.preprocess('1 lime (saften)');
        expect(result.cleaned, '1 lime');
        expect(result.hadParentheses, isTrue);
      });

      test('should remove multiple parenthetical segments', () {
        final result = IngredientPreprocessor.preprocess(
          '1 citron (saften) (skalet)',
        );
        expect(result.cleaned, '1 citron');
        expect(result.hadParentheses, isTrue);
      });

      test('should not set hadParentheses when no parens present', () {
        final result = IngredientPreprocessor.preprocess('2 dl mjölk');
        expect(result.cleaned, '2 dl mjölk');
        expect(result.hadParentheses, isFalse);
      });
    });

    group('optional marker removal', () {
      test('should remove ev marker', () {
        final result = IngredientPreprocessor.preprocess('ev 1 dl grädde');
        expect(result.cleaned, '1 dl grädde');
        expect(result.hadOptionalMarker, isTrue);
      });

      test('should remove valfritt marker', () {
        final result = IngredientPreprocessor.preprocess(
          'valfritt 2 msk socker',
        );
        expect(result.cleaned, '2 msk socker');
        expect(result.hadOptionalMarker, isTrue);
      });

      // BUT-1715, the twin of the "ca." case: the same trailing-`\b` bug sits
      // at this dotted-forms list too, so "ev." orphaned its period.
      test('should remove ev. with its period', () {
        final result = IngredientPreprocessor.preprocess('ev. 1 dl grädde');
        expect(result.cleaned, '1 dl grädde');
        expect(result.hadOptionalMarker, isTrue);
      });

      test('should not match ev inside a longer word', () {
        final result = IngredientPreprocessor.preprocess('2 dl eventuellt');
        expect(result.cleaned, isNot(contains('entuellt')));
      });

      test('should not set hadOptionalMarker when none present', () {
        final result = IngredientPreprocessor.preprocess('2 dl mjölk');
        expect(result.cleaned, '2 dl mjölk');
        expect(result.hadOptionalMarker, isFalse);
      });
    });

    group('substitution detection', () {
      test('detects "eller X" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'grädde (eller kokosmjölk)',
        );
        expect(result.substitutes, ['kokosmjölk']);
        expect(result.cleaned, 'grädde');
        expect(result.hadParentheses, isTrue);
      });

      test('detects "kan bytas mot X" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'smör (kan bytas mot olja)',
        );
        expect(result.substitutes, ['olja']);
        expect(result.cleaned, 'smör');
      });

      test('detects "kan bytas ut mot X" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'smör (kan bytas ut mot kokosolja)',
        );
        expect(result.substitutes, ['kokosolja']);
      });

      test('detects "X funkar också" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'vetemjöl (dinkelmjöl funkar också)',
        );
        expect(result.substitutes, ['dinkelmjöl']);
        expect(result.cleaned, 'vetemjöl');
      });

      test('detects "X fungerar också" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'vetemjöl (dinkelmjöl fungerar också)',
        );
        expect(result.substitutes, ['dinkelmjöl']);
      });

      test('detects "alternativt X" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'smör (alternativt kokosolja)',
        );
        expect(result.substitutes, ['kokosolja']);
        expect(result.cleaned, 'smör');
      });

      test('detects "X istället" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'grädde (havremjölk istället)',
        );
        expect(result.substitutes, ['havremjölk']);
        expect(result.cleaned, 'grädde');
      });

      test('detects "ersätt med X" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'smör (ersätt med margarin)',
        );
        expect(result.substitutes, ['margarin']);
      });

      test('detects "kan ersättas med X" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'mjölk (kan ersättas med havredryck)',
        );
        expect(result.substitutes, ['havredryck']);
      });

      test('detects "t.ex. X" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'olja (t.ex. rapsolja)',
        );
        expect(result.substitutes, ['rapsolja']);
      });

      test('detects "tex X" pattern', () {
        final result = IngredientPreprocessor.preprocess('olja (tex olivolja)');
        expect(result.substitutes, ['olivolja']);
      });

      test('detects "till exempel X" pattern', () {
        final result = IngredientPreprocessor.preprocess(
          'olja (till exempel rapsolja)',
        );
        expect(result.substitutes, ['rapsolja']);
      });

      test('non-substitution parentheses become hint', () {
        final result = IngredientPreprocessor.preprocess('lime (saften)');
        expect(result.substitutes, isEmpty);
        expect(result.preparationHint, 'saften');
      });

      test('handles both substitution and hint in separate parentheses', () {
        final result = IngredientPreprocessor.preprocess(
          'mjöl (fint) (eller majsstärkelse)',
        );
        expect(result.preparationHint, 'fint');
        expect(result.substitutes, ['majsstärkelse']);
      });

      test('substitutes field defaults to empty when no parentheses', () {
        final result = IngredientPreprocessor.preprocess('2 dl mjölk');
        expect(result.substitutes, isEmpty);
        expect(result.hadParentheses, isFalse);
      });

      test('includes substitutes in toString', () {
        final result = IngredientPreprocessor.preprocess(
          'grädde (eller kokosmjölk)',
        );
        final str = result.toString();
        expect(str, contains('substitutes'));
        expect(str, contains('kokosmjölk'));
      });
    });

    group('combined preprocessing', () {
      test('should handle multiple preprocessing steps', () {
        final result = IngredientPreprocessor.preprocess(
          '\u2022 ca 3-5 dl grädde (vispgrädde)',
        );
        expect(result.cleaned, '4 dl grädde');
        expect(result.hadBullet, isTrue);
        expect(result.hadApproximation, isTrue);
        expect(result.hadRange, isTrue);
        expect(result.hadParentheses, isTrue);
      });

      test('should preserve original text', () {
        const input = 'ca 3 dl mjölk';
        final result = IngredientPreprocessor.preprocess(input);
        expect(result.original, input);
      });

      test('should handle empty input', () {
        final result = IngredientPreprocessor.preprocess('');
        expect(result.cleaned, '');
        expect(result.hadBullet, isFalse);
        expect(result.hadApproximation, isFalse);
        expect(result.hadRange, isFalse);
        expect(result.hadOptionalMarker, isFalse);
        expect(result.hadParentheses, isFalse);
        expect(result.hadInstruction, isFalse);
      });

      test('should normalize extra whitespace', () {
        final result = IngredientPreprocessor.preprocess('  2   dl   mjölk  ');
        expect(result.cleaned, '2 dl mjölk');
      });
    });

    group('batch preprocessing', () {
      test('should preprocess multiple ingredients', () {
        final results = IngredientPreprocessor.preprocessMany([
          'ca 3 dl mjölk',
          '\u2022 2 ägg',
          '1 lime (saften)',
        ]);

        expect(results, hasLength(3));
        expect(results[0].cleaned, '3 dl mjölk');
        expect(results[0].hadApproximation, isTrue);
        expect(results[1].cleaned, '2 ägg');
        expect(results[1].hadBullet, isTrue);
        expect(results[2].cleaned, '1 lime');
        expect(results[2].hadParentheses, isTrue);
      });
    });

    group('PreprocessingResult', () {
      test('should include flags in toString', () {
        final result = IngredientPreprocessor.preprocess(
          '\u2022 ca 3 dl mjölk',
        );
        final str = result.toString();

        expect(str, contains('bullet'));
        expect(str, contains('approximation'));
        expect(str, contains('original'));
        expect(str, contains('cleaned'));
      });
    });
  });

  test('keepRanges leaves a written range as written', () {
    expect(
      IngredientPreprocessor.preprocess('6-8 ägg', keepRanges: true).cleaned,
      '6-8 ägg',
    );
    expect(
      IngredientPreprocessor.preprocess(
        '1 1/2 - 2 dl mjölk',
        keepRanges: true,
      ).cleaned,
      '1 1/2 - 2 dl mjölk',
    );
    expect(IngredientPreprocessor.preprocess('6-8 ägg').cleaned, '7 ägg');
  });

  group('BUT-2609: words and parentheses that have to stay', () {
    String cleaned(String row) =>
        IngredientPreprocessor.preprocess(row).cleaned;

    test('"till servering" inside a parenthesis leaves no half of it', () {
      final row = cleaned('2 dl grädde (+ ev extra till servering)');
      expect('('.allMatches(row).length, ')'.allMatches(row).length);
    });

    for (final (row, expected) in [
      ('smör till formen (1 msk)', 'smör'),
      ('olja till stekning (eller smör)', 'olja'),
      ('smör till formen (mjölkfritt), 1 msk', 'smör, 1 msk'),
      ('smör till formen (1 msk', 'smör'),
    ]) {
      test('a parenthesis inside the phrase goes with it: $row', () {
        expect(cleaned(row), expected);
      });
    }

    test('"av valfri färg" keeps the word it needs', () {
      expect(cleaned('1 paprika av valfri färg'), '1 paprika av valfri färg');
    });

    test('"valfri" elsewhere still goes', () {
      expect(cleaned('1 dl valfri nöt'), '1 dl nöt');
    });
  });
}
