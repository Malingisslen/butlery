import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_en.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';

/// BUT-2756: these questions lead to the signed-in person's OWN allergen list.
/// Asking about the household there saves someone else's allergy as one's own,
/// without that person's consent.
void main() {
  for (final l10n in [AppLocalizationsSv(), AppLocalizationsEn()]) {
    test('own-allergen questions ask about "you" (${l10n.localeName})', () {
      final questions = {
        'onboardingAllergenTitle': l10n.onboardingAllergenTitle,
        'onboardingWelcomeQuestionAllergens':
            l10n.onboardingWelcomeQuestionAllergens,
        'hemEmptyAllergyNote': l10n.hemEmptyAllergyNote.split('?').first,
        'guestAllergyTitle': l10n.guestAllergyTitle,
      };
      for (final MapEntry(:key, :value) in questions.entries) {
        expect(value, matches(RegExp(r'\b(du|you)\b')), reason: key);
        expect(value, isNot(matches(RegExp('hushåll|household'))), reason: key);
      }
    });

    test('they say where a child\'s allergies go (${l10n.localeName})', () {
      expect(l10n.onboardingAllergenNote, contains(l10n.familyTitle));
      expect(l10n.hemEmptyAllergyNote, contains(l10n.familyTitle));
      expect(
        l10n.guestAllergyBody,
        matches(RegExp("Barns allergier|children's allergies")),
      );
    });
  }
}
