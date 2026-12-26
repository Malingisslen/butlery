/// A dish and a stand-in for the swap service, for the tests of "Anpassa".
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

const oat = SwapOption(
  name: 'havregrädde',
  row: '2 dl havregrädde',
  atHome: true,
);
const soy = SwapOption(name: 'sojagrädde', row: '2 dl sojagrädde');
const cream = SwappableRow(
  index: 0,
  food: 'vispgrädde',
  row: '2 dl vispgrädde',
  options: [oat, soy],
);
const flour = SwappableRow(index: 1, food: 'vetemjöl', row: '2 msk vetemjöl');

Recipe dish({String? createdBy}) => RecipeFactory.build(
  id: 'r-gryta',
  title: 'Lasagne',
  ingredients: const ['2 dl vispgrädde', '2 msk vetemjöl', '1 gul lök'],
  instructions: const ['Rör ner vetemjölet.'],
  createdBy: createdBy,
  rating: null,
);

EntryVariant swapOn(int index, String row) => EntryVariant(
  ingredientIndex: index,
  lineHash: LineChoices.hashOf(dish().core.ingredients[index]),
  chosen: row,
  kind: EntryVariantKind.swap,
);

const milkFree = DishAdaptation(
  keys: {'mjölk'},
  rows: [cream],
  verdict: AdaptedVerdict.free,
);

class FakeAdaptations implements DishAdaptations {
  FakeAdaptations({
    this.first = const [milkFree],
    this.more = const [],
    this.rows = const [cream, flour],
    this.freeOf = const {},
    this.broken = false,
  });

  List<DishAdaptation> first;
  List<DishAdaptation> more;
  List<SwappableRow> rows;
  Set<String> freeOf;
  bool broken;

  /// Answers [judge]; unset leaves the dish being read.
  Completer<AdaptedVerdict>? judging;

  @override
  Future<DishAdaptationOffer> offersFor(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required UserAllergenPreferences avoided,
    List<PantryItem> pantry = const [],
  }) async => broken
      ? throw StateError('no registry')
      : DishAdaptationOffer(first: first, more: more);

  @override
  Future<List<SwappableRow>> rowsToSwap(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required UserAllergenPreferences avoided,
    List<PantryItem> pantry = const [],
  }) async => rows;

  @override
  Future<AdaptedVerdict> judge(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required Map<int, String> swaps,
    required Set<String> keys,
  }) => (judging = Completer()).future;

  @override
  Future<Set<String>> becameFreeOf(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required UserAllergenPreferences avoided,
  }) async => freeOf;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const prawns = IngredientData(
  id: 'prawn',
  swedish: 'Räkor',
  english: 'prawns',
  group: 'seafood',
  properties: {'crustacean'},
);

AdaptDishViewModel viewModelFor(
  FakeAdaptations adaptations, {
  List<EntryVariant> variants = const [],
}) => AdaptDishViewModel(
  recipe: dish(),
  variants: variants,
  adaptations: adaptations,
  avoided: () async => UserAllergenPreferences.none,
  pantry: () async => const [],
  search: (query) async =>
      'räkor'.startsWith(query.toLowerCase()) ? const [prawns] : const [],
)..load();

Widget adaptApp(
  Widget home, {
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: brightness == Brightness.dark
      ? AppTheme.darkTheme
      : AppTheme.lightTheme,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: Scaffold(body: SingleChildScrollView(child: home)),
);
