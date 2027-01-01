/// What the import's question about AI says (FO-27): the new text once AI
/// reads recipe links, the old one until then (Malin 2026-12-27).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/widgets/import/ai_not_read_dialog.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

const _rest = {
  'sv':
      'Säger du ja skickas texten till Google för att läsas. Ditt ja gäller '
      'AI-tolkning i appen tills du ändrar det under Integritet.',
  'en':
      'If you say yes, the text is sent to Google to be read. Your yes covers '
      'AI reading in the app until you change it under Privacy.',
};
const _old = {
  'sv': 'Appen hittade inget helt recept på egen hand.',
  'en': 'The app found no complete recipe on its own.',
};
const _new = {
  'sv': 'Appen kunde inte läsa hela receptet säkert på egen hand.',
  'en': 'The app could not read the whole recipe reliably on its own.',
};

void main() {
  setUp(BaseUnitTest.setupUnitWithProductionLocator);
  tearDown(() async {
    production.ServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  for (final isOn in [false, true]) {
    for (final language in ['sv', 'en']) {
      testWidgets('AI for links ${isOn ? 'on' : 'off'}, $language', (
        tester,
      ) async {
        final flags = _MockFlags();
        when(() => flags.isEnabled(any())).thenReturn(false);
        when(
          () => flags.isEnabled(FeatureFlags.enableAiPageLines),
        ).thenReturn(isOn);
        TestServiceLocator.registerMock<FeatureFlagService>(flags);

        bool? answer;
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => answer = await askAboutAiReading(
                  context,
                  AiNotRead.consentMissing,
                ),
                child: const Text('fråga'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('fråga'));
        await tester.pumpAndSettle();

        final (shown, hidden) = isOn ? (_new, _old) : (_old, _new);
        expect(
          find.text('${shown[language]} ${_rest[language]}'),
          findsOneWidget,
        );
        expect(find.textContaining(hidden[language]!), findsNothing);

        final l10n = lookupAppLocalizations(Locale(language));
        await tester.tap(find.text(l10n.textAiConsentAccept));
        await tester.pumpAndSettle();
        expect(answer, isTrue);
      });
    }
  }

  testWidgets('a note stands in a paragraph of its own, and the consent text '
      'is word for word the same', (tester) async {
    final l10n = lookupAppLocalizations(const Locale('sv'));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => askAboutAiReading(
              context,
              AiNotRead.consentMissing,
              note: l10n.importReadWithAiReplacesEdits,
            ),
            child: const Text('fråga'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('fråga'));
    await tester.pumpAndSettle();

    final consent = find.text('${_old['sv']} ${_rest['sv']}');
    final note = find.text(l10n.importReadWithAiReplacesEdits);
    expect(consent, findsOneWidget);
    expect(
      tester.getTopLeft(note).dy,
      greaterThan(tester.getBottomLeft(consent).dy),
    );
    expect(tester.getTopLeft(note).dx, tester.getTopLeft(consent).dx);
  });
}
