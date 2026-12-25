// The red suggestion row under an ingredient the household cannot eat: it
// shows only when the filter reads the line as containing a tracked allergen
// AND a safe substitute exists, a tap hands the substitute to the page, and
// the swapped recipe line keeps the amount.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/recipe/ingredient_suggestion_row.dart';

class _MockFilter extends Mock implements SubstitutionSafetyFilter {}

class _MockSuggestions extends Mock implements SubstitutionSuggestionService {}

const _oat = IngredientSubstitution(name: 'havregrädde', ratio: 1);
const _soy = IngredientSubstitution(name: 'sojagrädde', ratio: 1);
const _keys = {'mjölk'};

_MockFilter _filter({
  IngredientAllergenReading reading = const IngredientAllergenContains({
    'mjölk',
  }, lineIdentified: true),
  List<IngredientSubstitution> safe = const [_oat],
}) {
  final f = _MockFilter();
  when(
    () => f.containedKeys(
      ingredientName: any(named: 'ingredientName'),
      allergenKeys: any(named: 'allergenKeys'),
    ),
  ).thenAnswer((_) async => reading);
  when(
    () => f.safeFor(
      candidates: any(named: 'candidates'),
      allergenKeys: any(named: 'allergenKeys'),
    ),
  ).thenAnswer((_) async => safe);
  return f;
}

_MockSuggestions _suggestions([
  List<IngredientSubstitution> list = const [_soy, _oat],
]) {
  final s = _MockSuggestions();
  when(() => s.suggestFor(any())).thenAnswer((_) async => list);
  return s;
}

Future<void> _pump(
  WidgetTester tester, {
  required _MockFilter filter,
  required _MockSuggestions suggestions,
  ValueChanged<IngredientSubstitution>? onSwap,
  Set<String> keys = _keys,
  bool dark = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: IngredientSuggestionRow(
          ingredientName: 'grädde',
          allergenKeys: keys,
          onSwap: onSwap ?? (_) {},
          filter: filter,
          suggestions: suggestions,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(() {
    registerFallbackValue(<IngredientSubstitution>[]);
    registerFallbackValue(<String>{});
  });

  test('offers no substitute that cannot stand in the line', () async {
    final filter = _filter();
    final found = await findIngredientSuggestion(
      ingredientName: 'grädde',
      allergenKeys: _keys,
      filter: filter,
      suggestions: _suggestions(),
      fitsLine: (swap) => swap == _oat,
    );
    expect(found?.swap, _oat);
    verify(() => filter.safeFor(candidates: [_oat], allergenKeys: _keys));

    final none = await findIngredientSuggestion(
      ingredientName: 'grädde',
      allergenKeys: _keys,
      filter: filter,
      suggestions: _suggestions(),
      fitsLine: (_) => false,
    );
    expect(none, isNull);
  });

  testWidgets('says what it contains and names the safe substitute', (
    tester,
  ) async {
    await _pump(tester, filter: _filter(), suggestions: _suggestions());

    expect(find.textContaining('Innehåller mjölk. Byt till'), findsOneWidget);
    expect(find.textContaining('havregrädde'), findsOneWidget);
  });

  testWidgets('offers the first substitute the filter let through', (
    tester,
  ) async {
    final f = _filter(safe: const [_oat]);
    await _pump(tester, filter: f, suggestions: _suggestions());

    // The suggestion service listed sojagrädde first; the filter dropped it.
    expect(find.textContaining('sojagrädde'), findsNothing);
    expect(find.textContaining('havregrädde'), findsOneWidget);
  });

  testWidgets('a tap hands the substitute to the page', (tester) async {
    IngredientSubstitution? swapped;
    await _pump(
      tester,
      filter: _filter(),
      suggestions: _suggestions(),
      onSwap: (s) => swapped = s,
    );

    await tester.tap(find.textContaining('Byt till'));
    expect(swapped, _oat);
  });

  testWidgets('shows nothing when no substitute is safe', (tester) async {
    await _pump(
      tester,
      filter: _filter(safe: const []),
      suggestions: _suggestions(),
    );
    expect(find.textContaining('Byt till'), findsNothing);
  });

  for (final entry in <String, IngredientAllergenReading>{
    'clear': const IngredientAllergenClear(),
    'unknown': const IngredientAllergenUnknown(),
    'a dish compound read through its base': const IngredientAllergenContains(
      {'mjölk'},
      lineIdentified: false,
    ),
  }.entries) {
    testWidgets('shows nothing when the ingredient reads as ${entry.key}', (
      tester,
    ) async {
      await _pump(
        tester,
        filter: _filter(reading: entry.value),
        suggestions: _suggestions(),
      );
      expect(find.textContaining('Byt till'), findsNothing);
    });
  }

  testWidgets('shows nothing when there are no substitutes to filter', (
    tester,
  ) async {
    await _pump(
      tester,
      filter: _filter(),
      suggestions: _suggestions(const []),
    );
    expect(find.textContaining('Byt till'), findsNothing);
  });

  testWidgets('shows nothing without tracked allergens', (tester) async {
    await _pump(
      tester,
      filter: _filter(),
      suggestions: _suggestions(),
      keys: const {},
    );
    expect(find.textContaining('Byt till'), findsNothing);
  });

  testWidgets('shows nothing when a lookup throws', (tester) async {
    final f = _filter();
    when(
      () => f.containedKeys(
        ingredientName: any(named: 'ingredientName'),
        allergenKeys: any(named: 'allergenKeys'),
      ),
    ).thenThrow(StateError('offline'));
    await _pump(tester, filter: f, suggestions: _suggestions());
    expect(find.textContaining('Byt till'), findsNothing);
  });

  testWidgets('the row is one button naming the action and shows in dark', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      filter: _filter(),
      suggestions: _suggestions(),
      dark: true,
    );
    expect(find.bySemanticsLabel(RegExp('^Byt ut ingrediensen')), findsOne);
    handle.dispose();
  });

  group('swappedIngredientLine', () {
    test('keeps the amount and unit and replaces the name', () {
      expect(swappedIngredientLine('2 dl grädde', _oat), '2 dl havregrädde');
    });

    test('gives no line when there is no name to replace', () {
      expect(swappedIngredientLine('', _oat), isNull);
    });
  });
}
