// BUT-2560: "kyckling och <unknown>" gives a chicken dish, and the word the
// wish field does not read must be on screen, or it is lost without a notice.
// (BUT-2794 now reads "lax", so these cases use a true unknown word.)
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/menu/parsed_extraction_chips.dart';

void main() {
  late Lexicon lexicon;

  setUpAll(() async {
    lexicon = await const CodeLexiconProvider().load();
  });

  for (final (wish, unread) in const [
    ('kyckling och xyzflorb', 'xyzflorb'),
    ('helst xyzflorb', 'xyzflorb'),
    ('99999999999999999999 middagar', '99999999999999999999 middagar'),
  ]) {
    testWidgets('"$wish" shows "$unread" as not understood', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: ParsedExtractionChips(
              parsed: MenuConstraintParser.parse(wish, lexicon),
            ),
          ),
        ),
      );
      final l10n = AppLocalizationsSv();
      expect(find.text(l10n.weeklyMenuChipsNotUnderstood), findsOneWidget);
      expect(find.textContaining(unread), findsWidgets);
    });
  }
}
