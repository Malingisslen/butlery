/// BUT-2483 D2 on the real MenuViewModel: the dishes a suggestion took only
/// because a choice frees them belong to the suggestion on screen. They are
/// known after the generation, a cancelled run gives back the earlier
/// suggestion's, a cleared menu has none, and hand placement is offered the
/// menu without them.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/week_admission.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';
import '../../services/menu/entry_choice_fixtures.dart';
import 'menu_viewmodel_suggestion_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SuggestionRig rig;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() => rig = SuggestionRig(butterOrMargarine()));

  tearDown(() => rig.vm.dispose());

  test('a generated menu names the dish taken by choice, and hand placement '
      'is offered the menu without it', () async {
    await rig.generate([rig.soup, rig.extra]);

    expect(rig.vm.choiceAdmitted!.recipeIds, {'kaka'});
    expect(rig.vm.menuWithoutChoiceAdmitted['Middag']!.map((r) => r.id), [
      'soup',
    ]);
    expect(rig.vm.menu['Middag']!.map((r) => r.id), ['soup', 'kaka']);
  });

  test('a cancelled run gives back the dishes of the suggestion that stays '
      'on screen', () async {
    await rig.generate([rig.soup, rig.extra]);
    // The next run has no such dish, and is cancelled once its own menu is
    // already on screen.
    rig.setLibrary([rig.soup]);
    rig.menuService.next = {
      'Middag': [rig.soup],
    };
    rig.analytics.held = Completer<void>();
    final run = rig.vm.generateMenu(
      '1 middag',
      scope: suggestionWeek,
      admission: () async => const WeekAdmission(),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(
      rig.vm.choiceAdmitted!.recipeIds,
      isEmpty,
      reason: 'premise: the new run got as far as its own menu',
    );

    rig.vm.cancelGeneration();
    rig.analytics.held!.complete();
    await run;

    expect(rig.vm.menu['Middag']!.map((r) => r.id), ['soup', 'kaka']);
    expect(rig.vm.choiceAdmitted!.recipeIds, {'kaka'});
  });

  test('a week that cannot save a choice gets a menu with none', () async {
    await rig.generate([rig.soup], admission: null);
    expect(rig.vm.choiceAdmitted, isNull);
  });

  test('a cleared menu has none', () async {
    await rig.generate([rig.soup, rig.extra]);
    rig.vm.clearMenu();
    expect(rig.vm.choiceAdmitted, isNull);
  });

  test('a restored draft does not show one without its choice', () async {
    // The wish alone refuses the dish: this person tracks nothing, so the
    // household filter a restore runs cannot drop it.
    rig.stubTracked({});
    rig.menuService.lastChoiceAdmitted = (
      recipeIds: {'kaka'},
      wishAllergens: {'mjölk'},
    );
    final first = rig.newViewModel(draftOwner: 'u1');
    addTearDown(first.dispose);
    await rig.generate(
      [rig.soup, rig.extra],
      on: first,
    );
    expect(first.choiceAdmitted!.recipeIds, {'kaka'}, reason: 'premise');
    final next = rig.newViewModel(draftOwner: 'u1');
    addTearDown(next.dispose);
    // The draft is written without being awaited.
    await pumpEventQueue();
    await next.checkForDraft();
    await next.restoreDraft();

    expect(menuIds(next.menu), ['soup']);
  });
}
