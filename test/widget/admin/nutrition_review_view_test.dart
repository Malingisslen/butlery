import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/tagging/ingredient_change_request.dart';
import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/models/tagging/nutrition_verdict.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/nutrition/nutrition_review_service.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/viewmodels/admin/nutrition_review_viewmodel.dart';
import 'package:butlery/viewmodels/admin/pending_proposals_viewmodel.dart';
import 'package:butlery/views/admin/nutrition_review_view.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/ingredient_review_fixtures.dart';

Map<String, dynamic> _row(String id, {String verdict = 'ok', int uses = 0}) => {
  'id': id,
  'sig': 'sig-$id',
  'name': id,
  'kind': 'food',
  'foodId': '1',
  'food': 'Mat $id',
  'state': '-',
  'gPerDl': '80',
  'units': 'burk:240',
  'check': 'agent',
  'verdict': verdict,
  'uncompared': false,
  'uses': uses,
  'cmp': verdict == 'flag'
      ? [
          {
            'unit': 'dl',
            'src': 'mvt',
            'ours': '80',
            'g': '100.0',
            'name': 'Linser',
            'variant': 'desiliter',
            'approx': false,
            'all': ['100.0'],
            'dev': -20,
            'flag': true,
          },
        ]
      : [],
};

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _FakeNutritionService extends NutritionService {
  _FakeNutritionService()
    : super(householdRepository: _MockHouseholds(), currentUserId: () => 'a');

  @override
  Future<NutritionTable> table() async => NutritionTable.fromJsonStrings(
    foodsJson: jsonEncode({
      'version': 'test',
      'foods': [
        {'id': 7, 'name': 'Havregryn'},
        {'id': 8, 'name': 'Havredryck'},
      ],
    }),
    matchingJson: jsonEncode({'ingredients': <String, dynamic>{}}),
  );
}

class _LvFailsService extends NutritionReviewService {
  _LvFailsService(http.Client client) : super(httpClient: client);

  @override
  Future<Map<String, NutritionLvRef>> loadLvRefs() async =>
      throw StateError('no access');
}

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  late FakeChangeRequestRepository repo;

  Future<NutritionReviewViewModel> pump(
    WidgetTester tester,
    List<Map<String, dynamic>> rows, {
    bool lvFails = false,
    NutritionService? nutritionService,
    List<IngredientChangeRequest> alreadyQueued = const [],
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repo = FakeChangeRequestRepository();
    final client = MockClient(
      (_) async =>
          http.Response(jsonEncode({'rows': rows, 'missing': <Object>[]}), 200),
    );
    final vm = NutritionReviewViewModel(
      service: lvFails
          ? _LvFailsService(client)
          : NutritionReviewService(httpClient: client),
      repository: repo,
      nutritionService: nutritionService,
    );
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: NutritionReviewView(
          viewModel: vm,
          pendingViewModel: PendingProposalsViewModel(repository: repo),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (alreadyQueued.isNotEmpty) {
      repo.pending.add(alreadyQueued);
      await tester.pumpAndSettle();
    }
    return vm;
  }

  testWidgets(
    'flagged rows come first and show the source comparison at 390 px',
    (
      tester,
    ) async {
      await pump(tester, [_row('havre'), _row('linser', verdict: 'flag')]);
      expect(tester.takeException(), isNull);
      expect(find.text('Flaggad'), findsOneWidget);
      expect(
        find.textContaining('Norge: 100.0 g/dl mot våra 80'),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.text('linser')).dy,
        lessThan(tester.getTopLeft(find.text('havre')).dy),
      );
    },
  );

  testWidgets('the sources and their licences are on the page', (tester) async {
    await pump(tester, [_row('havre')]);
    expect(
      find.text(AppLocalizationsSv().adminNutritionSources),
      findsOneWidget,
    );
  });

  testWidgets('Stämmer queues an ok verdict and marks the row', (tester) async {
    await pump(tester, [_row('havre')]);
    await tester.tap(find.byKey(const ValueKey('nutrition-approve-havre')));
    await tester.pumpAndSettle();
    expect(repo.created.single.nutrition!.action, NutritionVerdictAction.ok);
    expect(
      find.byKey(const ValueKey('nutrition-queued-havre')),
      findsOneWidget,
    );
  });

  testWidgets('Fel needs a comment before it can be saved', (tester) async {
    await pump(tester, [_row('havre')]);
    await tester.tap(find.byKey(const ValueKey('nutrition-wrong-havre')));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('nutrition-wrong-save'));
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.created, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('nutrition-wrong-comment')),
      'för låg vikt',
    );
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final v = repo.created.single.nutrition!;
    expect(v.action, NutritionVerdictAction.wrong);
    expect(v.comment, 'för låg vikt');
  });

  testWidgets('Ändra queues only an edit the server rules accept', (
    tester,
  ) async {
    await pump(tester, [_row('havre')]);
    await tester.tap(find.byKey(const ValueKey('nutrition-edit-havre')));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('nutrition-edit-save'));

    // Nothing changed yet: saving queues nothing.
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.created, isEmpty);

    // Four grams per dl is outside the rules: the field says so, no queue.
    await tester.enterText(find.byKey(const ValueKey('nutrition-gperdl')), '4');
    await tester.pumpAndSettle();
    expect(find.textContaining('mellan 5 och 150'), findsOneWidget);
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.created, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('nutrition-gperdl')),
      '90',
    );
    await tester.tap(find.byKey(const ValueKey('nutrition-state-ra')));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final v = repo.created.single.nutrition!;
    expect(v.action, NutritionVerdictAction.edit);
    expect(v.edit!.gPerDl, '90');
    expect(v.edit!.state, 'ra');
    expect(v.edit!.foodId, '1');
  });

  testWidgets('Ändra queues the food the admin picked in the search', (
    tester,
  ) async {
    await pump(
      tester,
      [_row('havre')],
      nutritionService: _FakeNutritionService(),
    );
    await tester.tap(find.byKey(const ValueKey('nutrition-edit-havre')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nutrition-pick-food')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('nutrition-food-search')),
      'havre',
    );
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('nutrition-food-8')),
        matching: find.byType(ButlerySheetListCard),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('nutrition-food-8')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nutrition-edit-save')));
    await tester.pumpAndSettle();
    expect(repo.created.single.nutrition!.edit!.foodId, '8');
  });

  testWidgets('a row already waiting in the queue is marked on arrival', (
    tester,
  ) async {
    await pump(
      tester,
      [_row('havre'), _row('linser')],
      alreadyQueued: [
        IngredientChangeRequest.nutritionVerdict(
          nutrition: const NutritionVerdict(
            rowKey: 'havre',
            sig: 'sig-havre',
            action: NutritionVerdictAction.ok,
          ),
        ).withIdentity(id: 'q1', createdBy: 'admin'),
      ],
    );
    expect(
      find.byKey(const ValueKey('nutrition-queued-havre')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('nutrition-queued-linser')), findsNothing);
  });

  testWidgets('a failed weight check shows a notice and keeps the list', (
    tester,
  ) async {
    await pump(tester, [_row('havre')], lvFails: true);
    expect(find.textContaining('vikter kunde inte läsas'), findsOneWidget);
    expect(find.text('havre'), findsOneWidget);
  });
}
