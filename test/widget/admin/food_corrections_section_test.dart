import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/admin/food_correction.dart';
import 'package:butlery/viewmodels/admin/food_corrections_viewmodel.dart';
import 'package:butlery/views/admin/widgets/food_corrections_section.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/ingredient_review_fixtures.dart';

FoodCorrection _correction(
  String id,
  FoodCorrectionKind kind,
  String target, {
  String name = 'vara',
  FoodCorrectionState? from,
  FoodCorrectionState? to,
}) => FoodCorrection(
  id: id,
  name: name,
  kind: kind,
  target: target,
  from: from,
  to: to,
  count: 3,
  lastSeenDay: '2026-12-20',
);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  Future<FakeFoodCorrectionRepository> pump(
    WidgetTester tester,
    List<FoodCorrection> items, {
    Object? fetchError,
  }) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = FakeFoodCorrectionRepository(items)..fetchError = fetchError;
    final vm = FoodCorrectionsViewModel(
      repository: repo,
      foodName: (_) async => null,
    );
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: SingleChildScrollView(
          child: FoodCorrectionsSection(viewModel: vm),
        ),
      ),
    );
    await vm.load();
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('says when there is nothing to review', (tester) async {
    await pump(tester, []);
    expect(find.text('Inga rättelser att gå igenom'), findsOneWidget);
  });

  testWidgets('a load error is shown with a retry', (tester) async {
    await pump(tester, [], fetchError: StateError('denied'));
    expect(
      find.textContaining('Kunde inte ladda rättelserna'),
      findsOneWidget,
    );
    expect(find.text('Inga rättelser att gå igenom'), findsNothing);
  });

  testWidgets('writes what was said for each kind and warns about removal', (
    tester,
  ) async {
    await pump(tester, [
      _correction('i', FoodCorrectionKind.ingredient, 'oats', name: '<b>x</b>'),
      _correction('f', FoodCorrectionKind.food, '12'),
      _correction(
        'a',
        FoodCorrectionKind.allergen,
        'mjölk',
        from: FoodCorrectionState.contains,
        to: FoodCorrectionState.free,
      ),
      _correction(
        'd',
        FoodCorrectionKind.diet,
        'vegansk',
        from: FoodCorrectionState.contains,
        to: FoodCorrectionState.free,
      ),
    ]);

    expect(find.text('<b>x</b>'), findsOneWidget);
    expect(find.text('Är: oats'), findsOneWidget);
    expect(find.text('Livsmedel nr 12'), findsOneWidget);
    expect(find.text('Mjölk: Innehåller → Innehåller inte'), findsOneWidget);
    expect(find.text('Vegansk: Passar inte → Passar'), findsOneWidget);
    expect(find.text('3 inskick, senast 2026-12-20'), findsNWidgets(4));
    expect(
      find.text('Tar bort en allergen: kräver källa och en andra granskare'),
      findsOneWidget,
    );
  });

  testWidgets('Klar removes the row; a failure keeps it and says so', (
    tester,
  ) async {
    final repo = await pump(tester, [
      _correction('i', FoodCorrectionKind.ingredient, 'oats'),
    ]);
    repo.onResolve = (_) async => throw StateError('offline');

    await tester.tap(find.text('Klar'));
    await tester.pumpAndSettle();
    expect(find.text('Är: oats'), findsOneWidget);
    expect(
      find.textContaining('Rättelsen kunde inte tas bort'),
      findsOneWidget,
    );

    repo.onResolve = null;
    await tester.tap(find.text('Klar'));
    await tester.pumpAndSettle();
    expect(find.text('Är: oats'), findsNothing);
    expect(repo.resolved, ['i']);
  });
}
