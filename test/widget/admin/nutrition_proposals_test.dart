import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/ingredient_change_request.dart';
import 'package:butlery/models/tagging/nutrition_verdict.dart';
import 'package:butlery/viewmodels/admin/food_corrections_viewmodel.dart';
import 'package:butlery/viewmodels/admin/pending_proposals_viewmodel.dart';
import 'package:butlery/views/admin/proposals_view.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/ingredient_review_fixtures.dart';

IngredientChangeRequest _nutrition(
  String id,
  String rowKey,
  NutritionVerdictAction action, {
  String comment = '',
  NutritionRowEdit? edit,
}) => IngredientChangeRequest.nutritionVerdict(
  nutrition: NutritionVerdict(
    rowKey: rowKey,
    sig: 'sig',
    action: action,
    comment: comment,
    edit: edit,
  ),
).withIdentity(id: id, createdBy: 'admin');

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  testWidgets('a nutrition verdict has its own title and line, and is no '
      'ingredient marker', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = FakeChangeRequestRepository();
    final vm = PendingProposalsViewModel(repository: repo);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: ProposalsView(
          correctionsViewModel: FoodCorrectionsViewModel(
            repository: FakeFoodCorrectionRepository(),
          ),
          viewModel: vm,
        ),
      ),
    );
    await tester.pump();
    repo.pending.add([
      _nutrition(
        'n1',
        'namn-linser',
        NutritionVerdictAction.wrong,
        comment: 'för hög vikt',
      ),
      _nutrition('n2', 'namn-havre', NutritionVerdictAction.ok),
      _nutrition(
        'n3',
        'namn-ris',
        NutritionVerdictAction.edit,
        edit: const NutritionRowEdit(
          foodId: '2',
          state: 'ra',
          gPerDl: '90',
          units: 'st:60',
        ),
      ),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('Näring: namn-linser'), findsOneWidget);
    expect(find.text('Fel: för hög vikt'), findsOneWidget);
    expect(find.text('Näring: namn-havre'), findsOneWidget);
    expect(find.text('Näring: namn-ris'), findsOneWidget);
    expect(find.text('Ändring: 2 · ra · 90 g/dl · st:60'), findsOneWidget);
    expect(find.text('Stämmer'), findsOneWidget);
    expect(
      vm.pendingNutritionKeys,
      {'namn-linser', 'namn-havre', 'namn-ris'},
    );
    expect(vm.pendingIngredientIds, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
