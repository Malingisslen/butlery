import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/widgets/common/search_note_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fixtures/search/search_eval.dart';

void main() {
  final library = searchLibrary();

  Future<void> pump(WidgetTester tester, String query) async {
    RecipeSearchMatcher.filter(library, query);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SearchNoteRow(query)),
      ),
    );
  }

  testWidgets('says nothing when the recipes meet the search', (tester) async {
    await pump(tester, 'pasta');
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('says which word was left out', (tester) async {
    await pump(tester, 'pasta krokofant');
    expect(
      find.text(
        'Inget recept har allt du skrev. Vi hoppade över ”krokofant”.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('says which word was searched for instead', (tester) async {
    await pump(tester, 'chocklad');
    expect(find.textContaining('Visar träffar för ”choklad'), findsOneWidget);
  });

  testWidgets('does not list the words of a whole sentence', (tester) async {
    await pump(tester, 'pasta krokofant zzyzx qwerty');
    expect(
      find.text(
        'Inget recept har allt du skrev. Här är det som passar bäst.',
      ),
      findsOneWidget,
    );
  });
}
