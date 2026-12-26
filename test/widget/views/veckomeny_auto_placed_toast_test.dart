/// BUT-2486 part 6: what the week menu tells the user right after a suggested
/// week was placed, with and without fridge and freezer boxes. Ändra efter
/// förslaget = A (Malin 2026-12-07): the receipt's way back is Ångra, which
/// takes the whole placement back.
///
/// Pinned at the mixin the view uses, `VeckomenyPlacementFlow.showAutoPlacedToast`,
/// with a mocked calendar view model that answers how many boxes were placed
/// and whether they could not be read. The end-to-end placement is in
/// `test/views/flows/veckomeny_lunchbox_days_flow_test.dart`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/dish_shortfall.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_placement_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_rewind_flow.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

class _MockPlanVm extends Mock implements WeeklyMenuPlanViewModel {}

class _FakeRewind extends Fake implements WeekRewind {}

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host>
    with VeckomenyRewindFlow<_Host>, VeckomenyPlacementFlow<_Host> {
  @override
  TextEditingController get promptController => TextEditingController();
  @override
  FocusNode get promptFocusNode => FocusNode();
  @override
  Future<void> setViewMode(VeckomenyViewMode mode) async {}
  @override
  void markRevealing() {}
  @override
  void markSuggestionPlaced(bool placed) {}
  @override
  Future<void> rememberReading(String text, {required bool isWish}) async {}
  @override
  bool get fillPantryFocus => false;
  @override
  Set<DayOfWeek> get usualDinnerDays => const {};
  @override
  Set<DayOfWeek> lunchboxDaysFor(ParsedMenuRequest? parsed) => const {};
  @override
  Future<void> afterMenuGenerated({
    required String text,
    required bool pantryFocus,
  }) async {}

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => showAutoPlacedToast(
      _placed,
      base: _base,
      partial: _partial,
      tallies: _tallies,
    ),
    child: const Text('visa'),
  );
}

int _placed = 0;
MenuPartialOutcome? _partial;
WishTallies? _tallies;
WeeklyMenuPlan? _base;

final _before = WeeklyMenuPlan(
  id: 'week-1',
  userId: 'u-1',
  weekStartDate: DateTime(2026, 12, 7),
  entries: const [],
  createdAt: DateTime(2026, 12, 7),
  updatedAt: DateTime(2026, 12, 7),
);

/// The week the suggestion published: three dinners on the week above.
final _published = _before
    .copyWith(
      entries: [
        for (final day in [DayOfWeek.mon, DayOfWeek.tue, DayOfWeek.wed])
          WeeklyMenuPlanEntry(
            id: 'e-${day.name}',
            day: day,
            slot: MealSlot.middag,
            recipeId: 'r-${day.name}',
            recipeTitle: 'Middag ${day.name}',
          ),
      ],
    )
    .nextRevision();

final _sv = AppLocalizationsSv();

void main() {
  late _MockPlanVm vm;

  setUpAll(() => registerFallbackValue(_FakeRewind()));

  setUp(() {
    vm = _MockPlanVm();
    when(() => vm.lastStockLunchCount).thenReturn(0);
    when(() => vm.lastStockLunchReadFailed).thenReturn(false);
    when(() => vm.lastLeftovers).thenReturn(LeftoverOutcome.none);
    when(() => vm.plan).thenReturn(_published);
    when(() => vm.rewindWeek(any())).thenAnswer((_) async => true);
  });

  Future<void> announce(
    WidgetTester tester, {
    required int placed,
    WeeklyMenuPlan? base,
    MenuPartialOutcome? partial,
    WishTallies? tallies,
  }) async {
    _placed = placed;
    _partial = partial;
    _tallies = tallies;
    _base = base;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
          value: vm,
          child: const _Host(),
        ),
      ),
    );
    await tester.tap(find.text('visa'));
    await tester.pump();
  }

  Finder text(String s) => find.text(s);

  testWidgets('dishes only: the plain receipt, no box wording', (tester) async {
    await announce(tester, placed: 3);

    expect(text(_sv.menuAutoPlacedToast(3)), findsOneWidget);
    expect(text(_sv.menuStockLunchesUnreadable), findsNothing);
  });

  testWidgets('a wish for safe cards that fell short is said in the receipt', (
    tester,
  ) async {
    await announce(
      tester,
      placed: 5,
      tallies: (safe: const WishTally(met: 3, of: 5), cheap: null),
    );

    expect(
      text('5 recept placerade i kalendern. 3 av 5 är säkra kort.'),
      findsOneWidget,
    );
  });

  testWidgets('a wish for cheap dishes that fell short is said after it', (
    tester,
  ) async {
    await announce(
      tester,
      placed: 5,
      tallies: (safe: null, cheap: const WishTally(met: 3, of: 5)),
    );
    expect(
      text('5 recept placerade i kalendern. 3 av 5 rätter är billiga.'),
      findsOneWidget,
    );
  });

  testWidgets('safe cards and cheap dishes that both fell short share the one '
      'receipt', (tester) async {
    await announce(
      tester,
      placed: 5,
      tallies: (
        safe: const WishTally(met: 4, of: 5),
        cheap: const WishTally(met: 1, of: 5),
      ),
    );
    expect(
      text(
        '5 recept placerade i kalendern. 4 av 5 är säkra kort. '
        '1 av 5 rätter är billig.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('dishes and boxes: one receipt naming both counts', (
    tester,
  ) async {
    when(() => vm.lastStockLunchCount).thenReturn(2);
    await announce(tester, placed: 3);

    expect(text(_sv.menuAutoPlacedWithBoxesToast(3, 2)), findsOneWidget);
    expect(text(_sv.menuAutoPlacedToast(3)), findsNothing);
  });

  testWidgets('boxes only: a receipt naming just the boxes', (tester) async {
    when(() => vm.lastStockLunchCount).thenReturn(2);
    await announce(tester, placed: 0);

    expect(text(_sv.menuAutoPlacedBoxesOnlyToast(2)), findsOneWidget);
    expect(text(_sv.menuAutoPlacedWithBoxesToast(0, 2)), findsNothing);
  });

  testWidgets('nothing placed and no boxes shows no receipt at all', (
    tester,
  ) async {
    await announce(tester, placed: 0);

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('boxes that could not be read are said so, and with nothing '
      'placed that is the only line', (tester) async {
    when(() => vm.lastStockLunchReadFailed).thenReturn(true);
    await announce(tester, placed: 0);

    expect(text(_sv.menuStockLunchesUnreadable), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('boxes that could not be read are still said after a dish '
      'receipt', (tester) async {
    when(() => vm.lastStockLunchReadFailed).thenReturn(true);
    await announce(tester, placed: 3);

    expect(text(_sv.menuAutoPlacedToast(3)), findsOneWidget);
    ScaffoldMessenger.of(
      tester.element(find.byType(SnackBar)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(text(_sv.menuStockLunchesUnreadable), findsOneWidget);
  });

  testWidgets('fewer dinners found than asked: says X av Y, only then', (
    tester,
  ) async {
    await announce(
      tester,
      placed: 3,
      partial: const MenuPartialOutcome(found: 2, requested: 5, missing: []),
    );

    expect(text(_sv.menuAutoPlacedPartialToast(2, 5)), findsOneWidget);
    expect(text(_sv.menuAutoPlacedToast(3)), findsNothing);
  });

  for (final (boxes, line) in [
    (0, _sv.menuAutoPlacedPartialToast(2, 5)),
    (2, '${_sv.menuAutoPlacedWithBoxesToast(2, 2)}.'),
  ]) {
    testWidgets('fewer dinners found, $boxes boxes: the receipt says what kept '
        'the others out', (tester) async {
      when(() => vm.lastStockLunchCount).thenReturn(boxes);
      await announce(
        tester,
        placed: 2,
        partial: const MenuPartialOutcome(
          found: 2,
          requested: 5,
          missing: [],
          why: DishShortfall(unsafe: 4),
        ),
      );

      expect(
        text(
          '$line Varför inte fler? 4 passar inte säkert allergier och kost.',
        ),
        findsOneWidget,
      );
    });
  }

  group('Ångra after the automatic placement', () {
    testWidgets('the receipt carries Ångra and no Ändra', (tester) async {
      await announce(tester, placed: 3, base: _before);

      expect(text(_sv.menuAutoPlacedToast(3)), findsOneWidget);
      expect(text(_sv.commonUndo), findsOneWidget);
      expect(text('Ändra'), findsNothing);
    });

    testWidgets('Ångra brings back the week as it was before the suggestion', (
      tester,
    ) async {
      await announce(tester, placed: 3, base: _before);

      // The snackbar slides in before its action takes a tap.
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(text(_sv.commonUndo));
      await tester.pump();

      final rewind =
          verify(() => vm.rewindWeek(captureAny())).captured.single
              as WeekRewind;
      expect(rewind.before, same(_before));
      expect(rewind.publishedRevId, _published.revId);
      expect(rewind.armedOn(_published), isTrue);
    });

    testWidgets('a week changed since the receipt is left alone, and the '
        'user is told', (tester) async {
      await announce(tester, placed: 3, base: _before);
      // An edit in the calendar made a newer revision of the same week.
      when(() => vm.plan).thenReturn(_published.nextRevision());

      // The snackbar slides in before its action takes a tap.
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(text(_sv.commonUndo));
      await tester.pump();

      // The receipt leaves first; the notice is next in the queue.
      await tester.pump(const Duration(seconds: 1));
      verifyNever(() => vm.rewindWeek(any()));
      expect(text(_sv.menuUndoWeekChanged), findsOneWidget);
    });

    testWidgets('without the week it was built on there is no Ångra', (
      tester,
    ) async {
      await announce(tester, placed: 3);

      expect(text(_sv.menuAutoPlacedToast(3)), findsOneWidget);
      expect(text(_sv.commonUndo), findsNothing);
    });
  });
}
