/// BUT-2548 B2: what the week menu's view model holds while two weeks are
/// filled from one wish.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/viewmodels/menu/menu_run_reads.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';
import 'menu_viewmodel_suggestion_harness.dart';

Recipe _dinner(String id) =>
    RecipeBuilder().withId(id).withTitle(id).withMealType('Middag').build();

class _Weeks extends Fake implements WeeklyMenuPlanService {
  @override
  Stream<WeekRevision> get revisions => const Stream.empty();

  @override
  Stream<String?> get weekWrites => const Stream.empty();
}

class _ReadingMenus extends SuggestionMenuService {
  bool? reads = true;
  int parses = 0;
  Object? error;

  @override
  bool? get readsWeeks => reads;

  @override
  Future<ParsedMenuRequest?> parsePrompt(
    String input, {
    MenuWeekScope? scope,
  }) async {
    parses++;
    if (error case final e?) throw e;
    return MenuConstraintParser.parse(
      input,
      CodeLexiconProvider.lexicon,
      readsWeeks: reads ?? false,
    );
  }
}

void main() {
  late SuggestionRig rig;

  setUpAll(BaseUnitTest.setupUnitWithProductionLocator);

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    rig = SuggestionRig(_dinner('stew'));
    rig.setLibrary([for (final id in 'abcd'.split('')) _dinner(id)]);
  });

  tearDown(() => rig.vm.dispose());

  test('a run over two weeks does not wait for the statistics', () async {
    rig.menuService.next = {
      'Middag': [_dinner('a')],
    };
    rig.analytics.held = Completer<void>();
    final service = _Weeks();
    final reads = MenuRunReads(service);
    addTearDown(reads.dispose);

    final end = await rig.vm
        .generateMenu('1 middag', scope: suggestionWeek, reads: reads)
        .timeout(const Duration(seconds: 5));
    expect(end, MenuGenerationEnd.completed);
    expect(menuIds(rig.vm.menu), ['a']);
    rig.analytics.held!.completeError(StateError('offline'));
    await pumpEventQueue();
    expect(rig.vm.hasError, isFalse);
  });

  test('the steps are one wait, also between the generations', () async {
    final vm = rig.vm;
    final seen = <bool>[];
    vm.addListener(() => seen.add(vm.isGenerating));

    await vm.whilePlanning(() async {
      await rig.generate([_dinner('a')]);
      expect(vm.isGenerating, isTrue, reason: 'between them');
      await rig.generate([_dinner('b')]);
      expect(vm.isGenerating, isTrue);
    });

    expect(vm.isGenerating, isFalse);
    expect(seen.take(seen.length - 1), everyElement(isTrue));
  });

  test('a step that throws ends the wait', () async {
    await expectLater(
      rig.vm.whilePlanning<void>(() async => throw StateError('no')),
      throwsStateError,
    );
    expect(rig.vm.isGenerating, isFalse);
  });

  test(
    'Avbryt ends the wait at once and puts the earlier suggestion back',
    () async {
      final vm = rig.vm;
      await rig.generate([_dinner('a')], prompt: 'första');
      final hold = rig.menuService.hold = Completer<void>();
      rig.menuService.next = {
        'Middag': [_dinner('b')],
      };
      final steps = vm.whilePlanning(
        () => vm.generateMenu('andra', scope: suggestionWeek),
      );
      await pumpEventQueue();
      expect(vm.isGenerating, isTrue);

      vm.cancelGeneration();
      expect(vm.isGenerating, isFalse);
      hold.complete();

      expect(await steps, MenuGenerationEnd.cancelled);
      expect(menuIds(vm.menu), ['a']);
      expect(vm.lastPrompt, 'första');
    },
  );

  test('the screen kept is put back whole after another generation', () async {
    final vm = rig.vm;
    await rig.generate([_dinner('a'), _dinner('b')], prompt: 'första');
    final putBack = vm.keepScreen();

    await rig.generate([_dinner('c')], prompt: 'andra');
    expect(menuIds(vm.menu), ['c']);
    putBack();

    expect(menuIds(vm.menu), ['a', 'b']);
    expect(vm.lastPrompt, 'första');
  });

  group('a wish for two weeks', () {
    late _ReadingMenus menus;
    late MenuViewModel vm;

    setUp(() {
      menus = _ReadingMenus();
      TestServiceLocator.registerMock<MenuService>(menus);
      vm = MenuViewModel(
        recipeService: rig.recipes,
        menuService: menus,
        analyticsService: rig.analytics,
      );
      addTearDown(vm.dispose);
    });

    test('is read whole', () async {
      final wish = await vm.readTwoWeekWish(' 10 middagar på två veckor ');
      expect(wish!.weeks, 2);
      expect(wish.slotRequests.single.totalCount, 10);
      expect((await vm.readTwoWeekWish('tre veckor'))!.weeksAsked, 3);
    });

    test('is none when it names one week, nothing or cannot be read', () async {
      expect(await vm.readTwoWeekWish('5 middagar'), isNull);
      expect(await vm.readTwoWeekWish('  '), isNull);
      menus.error = StateError('lexicon');
      expect(await vm.readTwoWeekWish('två veckor'), isNull);
    });

    test('is not looked for while the words are switched off', () async {
      for (final off in [false, null]) {
        menus.reads = off;
        expect(vm.readsWeeks, isFalse);
        expect(await vm.readTwoWeekWish('två veckor'), isNull);
      }
      expect(menus.parses, 0);
    });
  });
}
