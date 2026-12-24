/// BUT-2518/2519 del 4: the two sheets that bake one of the user's own
/// recipes into the dish being edited.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_sheets.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  final pot = RecipeFactory.build(
    id: 'pot',
    title: 'Pot au feu',
    ingredients: ['800 g högrev', '2 morötter'],
  );
  final dish = RecipeFactory.build(id: 'dish', title: 'Dillkött');
  final kram = RecipeFactory.build(id: 'kram', title: 'Vaniljkräm');
  final tom = RecipeFactory.build(id: 'tom', title: 'Tom', ingredients: ['  ']);
  final sas = RecipeFactory.build(id: 'sas', title: 'Sås').copyWith(
    embeddedParts: const [
      EmbeddedPart(
        heading: 'Fond',
        sourceTitle: 'Fond',
        status: EmbeddedPartStatus.missing,
      ),
    ],
  );

  group('PickPartSheet', () {
    Future<Recipe?> pick(WidgetTester tester, Finder? target) async {
      Recipe? picked;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  picked = await Navigator.of(context).push<Recipe>(
                    MaterialPageRoute(
                      builder: (_) => Material(
                        child: PickPartSheet(
                          recipes: [dish, kram, pot, sas, tom],
                          editingRecipeId: 'dish',
                          bakedSourceIds: const {'kram'},
                        ),
                      ),
                    ),
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (target == null) return null;
      await tester.tap(target);
      await tester.pumpAndSettle();
      return picked;
    }

    testWidgets('lists own recipes but not the dish itself or an empty one', (
      tester,
    ) async {
      await pick(tester, null);
      expect(find.text('Pot au feu'), findsOneWidget);
      expect(find.text('Dillkött'), findsNothing);
      expect(find.text('Tom'), findsNothing);
    });

    testWidgets('a no the search cannot read is asked about', (tester) async {
      await pick(tester, null);
      await tester.enterText(find.byType(EditableText), 'räkor kliar');
      await tester.pumpAndSettle();
      expect(find.textContaining('Vi är osäkra på ”kliar”'), findsOneWidget);
    });

    testWidgets('picking a recipe returns it', (tester) async {
      expect(await pick(tester, find.text('Pot au feu')), same(pot));
    });

    testWidgets('an already baked or part-missing recipe cannot be picked', (
      tester,
    ) async {
      expect(await pick(tester, find.text('Vaniljkräm')), isNull);
      expect(find.text('Redan inbakad'), findsOneWidget);
      await tester.tap(find.text('Sås'));
      await tester.pumpAndSettle();
      expect(find.text('Saknar en del. Lägg in den först.'), findsOneWidget);
      expect(find.byType(PickPartSheet), findsOneWidget);
    });
  });

  group('BakeInSheet', () {
    Future<BakeChoice?> bake(
      WidgetTester tester,
      Future<void> Function() actions,
    ) async {
      BakeChoice? choice;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  choice = await Navigator.of(context).push<BakeChoice>(
                    MaterialPageRoute(
                      builder: (_) =>
                          Material(child: BakeInSheet(original: pot)),
                    ),
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await actions();
      return choice;
    }

    testWidgets('shows the rows at the chosen amount and returns the choice', (
      tester,
    ) async {
      final choice = await bake(tester, () async {
        await tester.tap(find.byKey(const ValueKey('part_scale_0.5')));
        await tester.pumpAndSettle();
        expect(find.text('400 g högrev'), findsOneWidget);
        await tester.tap(find.text('1 morötter'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('part_bake_in')));
        await tester.pumpAndSettle();
      });
      expect(choice?.scale, 0.5);
      expect(choice?.excluded, {1});
    });

    testWidgets('with every row unticked nothing can be baked in', (
      tester,
    ) async {
      final choice = await bake(tester, () async {
        await tester.tap(find.byKey(const ValueKey('part_line_0')));
        await tester.tap(find.byKey(const ValueKey('part_line_1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('part_bake_in')));
        await tester.pumpAndSettle();
      });
      expect(choice, isNull);
      expect(find.byType(BakeInSheet), findsOneWidget);
    });
  });
}
