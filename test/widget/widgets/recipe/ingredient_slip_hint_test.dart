/// "Menade du mjölk?" under an ingredient row (mockup approved 2026-12-24).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/widgets/recipe/recipe_form/sectioned_ingredient_list_builder.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockRegistry extends Mock implements IngredientRegistryService {}

void main() {
  const question = 'Menade du mjölk?';
  late List<TextEditingController> lines;
  late List<(int, String)> changes;

  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));

  setUp(() {
    final registry = _MockRegistry();
    when(() => registry.allIngredients).thenReturn({'mjölk', 'kyckling'});
    if (GetIt.instance.isRegistered<IngredientRegistryService>()) {
      GetIt.instance.unregister<IngredientRegistryService>();
    }
    GetIt.instance.registerSingleton<IngredientRegistryService>(registry);
    lines = [
      TextEditingController(text: '2 dl '),
      TextEditingController(text: '400 g kycklign'),
    ];
    changes = [];
  });

  tearDown(() {
    GetIt.instance.unregister<IngredientRegistryService>();
    for (final line in lines) {
      line.dispose();
    }
  });

  Widget form({bool asks = true}) => createLocalizedTestApp(
    wrapInScrollView: true,
    child: SectionedIngredientListBuilder(
      label: 'Ingrediens',
      rows: [for (final _ in lines) const LineRow()],
      lineControllers: lines,
      headingControllerFor: (_) => lines.first,
      onLineChanged: (index, value) => changes.add((index, value)),
      onAddLine: () {},
      onLastLineFilled: () {},
      onRemoveLine: (_) {},
      onReorder: (_, __) {},
      onAddHeading: () {},
      onRemoveHeading: (_) {},
      onMoveLineToSection: (_, __) {},
      canAddHeading: true,
      asksAboutSlips: asks,
    ),
  );

  /// Types [text] in the first row and goes on to the next one.
  Future<void> typeAndLeave(WidgetTester tester, String text) async {
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump();
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
  }

  testWidgets('it asks when the row is left, not while it is typed', (
    tester,
  ) async {
    await tester.pumpWidget(form());
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '2 dl mjökl');
    await tester.pump();
    expect(find.text(question), findsNothing);

    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    expect(find.text(question), findsOneWidget);
    expect(lines.first.text, '2 dl mjökl');
  });

  testWidgets('Byt changes that word and saves the row', (tester) async {
    await tester.pumpWidget(form());
    await typeAndLeave(tester, '2 dl Mjökl, ljummen');
    changes.clear();

    await tester.tap(find.text('Byt'));
    await tester.pumpAndSettle();

    expect(lines.first.text, '2 dl Mjölk, ljummen');
    expect(changes, [(0, '2 dl Mjölk, ljummen')]);
    expect(find.text(question), findsNothing);
  });

  testWidgets('Behåll leaves the row and does not ask again', (tester) async {
    await tester.pumpWidget(form());
    await typeAndLeave(tester, '2 dl mjökl');

    await tester.tap(find.text('Behåll'));
    await tester.pumpAndSettle();
    expect(lines.first.text, '2 dl mjökl');
    expect(find.text(question), findsNothing);

    await typeAndLeave(tester, '2 dl mjök');
    await typeAndLeave(tester, '2 dl mjökl');
    expect(find.text(question), findsNothing);
  });

  testWidgets('a row nobody changed is not asked about', (tester) async {
    await tester.pumpWidget(form());
    await tester.tap(find.byType(TextField).last);
    await tester.pump();
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Menade du'), findsNothing);
  });

  testWidgets('the question goes with its text when rows change place', (
    tester,
  ) async {
    await tester.pumpWidget(form());
    await typeAndLeave(tester, '2 dl mjökl');
    expect(find.text(question), findsOneWidget);

    // The first row was removed: the second takes its place.
    lines.removeAt(0).dispose();
    await tester.pumpWidget(form());
    await tester.pumpAndSettle();
    expect(find.textContaining('Menade du'), findsNothing);
  });

  testWidgets('steps are never asked about', (tester) async {
    await tester.pumpWidget(form(asks: false));
    await typeAndLeave(tester, 'Häll i mjökl');
    expect(find.text(question), findsNothing);
  });
}
