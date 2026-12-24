/// Hosts for "Jämför med originalet" (BUT-2598): the recipe's own tab, the
/// saved text in place of a page that is gone, and the marked differences.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/recipe/original_diff.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_compare_viewmodel.dart';
import 'package:butlery/views/recipe_detail/original_diff_view.dart';
import 'package:butlery/views/recipe_detail/recipe_compare_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/own_recipes_only.dart';
import '../state_host.dart';

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

RecipeIngredient _row(String section, String raw) =>
    RecipeIngredient(name: raw, raw: raw, section: section);

Recipe _recipe(
  String id, {
  required int minutes,
  required List<RecipeIngredient> rows,
  required List<String> steps,
}) => RecipeFactory.build(
  id: id,
  title: 'Köttbullar med gräddsås',
  ingredients: [for (final r in rows) r.raw],
  instructions: steps,
  sourceUrl: 'https://www.matbloggen.se/kottbullar',
  timeMinutes: minutes,
  portions: 4,
).copyWith(structuredIngredients: rows);

final _mine = _recipe(
  'mine',
  minutes: 45,
  rows: [
    _row('Köttbullar', '800 g köttfärs'),
    _row('Köttbullar', '1 ägg'),
    _row('Köttbullar', '1 dl ströbröd'),
    _row('Sås', '2 dl havredryck'),
    _row('Sås', '1 msk soja'),
  ],
  steps: [
    'Blanda köttfärs, ägg och ströbröd.',
    'Rulla till bullar och stek i 12 minuter.',
    'Koka ihop såsen och servera med mormors lingon.',
  ],
);

final _original = _recipe(
  'original',
  minutes: 30,
  rows: [
    _row('Köttbullar', '500 g köttfärs'),
    _row('Köttbullar', '1 ägg'),
    _row('Köttbullar', '1 dl ströbröd'),
    _row('Köttbullar', '1 gul lök'),
    _row('Sås', '2 dl vispgrädde'),
    _row('Sås', '1 msk soja'),
  ],
  steps: [
    'Blanda köttfärs, ägg och ströbröd.',
    'Låt smeten vila i tio minuter.',
    'Rulla till bullar och stek i 10 minuter.',
    'Koka ihop såsen och servera med mormors lingon.',
  ],
);

const _savedText = '''
Köttbullar med gräddsås

4 portioner, 30 minuter

500 g köttfärs
1 ägg
1 dl ströbröd
1 gul lök

Blanda köttfärs, ägg och ströbröd. Låt smeten vila i tio minuter.''';

_MockRecipes _registerRecipes() {
  final recipes = _MockRecipes();
  when(() => recipes.getRecipeById(any())).thenReturn(_mine);
  when(
    () => recipes.readSourceText(any()),
  ).thenAnswer((_) async => _savedText);
  TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
  return recipes;
}

/// A page that turns out to be gone.
class _GonePage extends StatefulWidget {
  const _GonePage(this.onFailed);

  final VoidCallback onFailed;

  @override
  State<_GonePage> createState() => _GonePageState();
}

class _GonePageState extends State<_GonePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onFailed());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Future<Widget> _compare(HostContext ctx) async {
  _registerRecipes();
  return RecipeCompareView(
    recipe: _mine,
    canEdit: true,
    canShowPages: true,
    pageBuilder: (_, {required page, required onHost, required onFailed}) =>
        _GonePage(onFailed),
  );
}

final reviewCompareHosts = <String, StateHost>{
  'RecipeCompareView': const StateHost(build: _compare),
  'RecipeCompareOriginal': StateHost(
    build: _compare,
    reach: (tester, ctx) async {
      await tester.tap(find.text('Originalet'));
      await tester.pumpAndSettle();
    },
  ),
  'OriginalDiffView': StateHost(
    build: (ctx) async {
      final recipes = _registerRecipes();
      final importManager = MockImportManager();
      registerFallbackValue(
        SourceArtefact(
          type: SourceArtefactType.url,
          payload: '',
          fetchedAt: DateTime(2026),
        ),
      );
      when(
        () => importManager.reimportFromArtefact(
          any(),
          sourceUrl: any(named: 'sourceUrl'),
        ),
      ).thenAnswer((_) async => ImportManagerResult.success(_original));
      TestServiceLocator.registerMock<ImportManager>(importManager);
      final vm = RecipeCompareViewModel(
        recipe: _mine,
        canEdit: true,
        recipeService: recipes,
        importManager: () => importManager,
      );
      ctx.disposers.add(vm.dispose);
      await vm.reread();
      // One of each kind chosen, so that every look of a row is drawn.
      final rows = vm.diff!.differences;
      vm
        ..choose(
          rows.firstWhere((d) => d.field == DifferenceField.time),
          chosen: true,
        )
        ..choose(
          rows.firstWhere(
            (d) =>
                d.kind == DifferenceKind.missing &&
                d.field == DifferenceField.ingredient,
          ),
          chosen: true,
        );
      return OriginalDiffView(viewModel: vm);
    },
  ),
};
