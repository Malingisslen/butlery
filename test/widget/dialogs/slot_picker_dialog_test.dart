// test/widget/dialogs/slot_picker_dialog_test.dart
//
// BUT-999: pins the multi-select slot picker wiring — toggling N day/slot
// cells, confirm-button count disclosure, and the popped MultiSlotSelection
// payload — plus the single-select regression (one tap pops immediately,
// exactly the BUT-1029 behavior the bulk-add flow depends on).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/widgets/common/dialogs/slot_picker_dialog.dart';
import 'package:butlery/widgets/common/dialogs/slot_spill_panel.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/semantics_announcement.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import '../../infrastructure/helpers/ink_fill.dart';
import '../../infrastructure/helpers/word_break_finder.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cell_frame.dart';

class _MockPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

void main() {
  late _MockPlanService planService;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    planService = _MockPlanService();
    when(() => planService.readWeek(any())).thenAnswer(
      (invocation) async => WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(
          userId: 'u',
          date: IsoWeekUtils.weekStartOf(
            invocation.positionalArguments.single as DateTime,
          ),
        ),
        readFailed: false,
      ),
    );
    TestServiceLocator.registerMock<WeeklyMenuPlanService>(planService);
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  /// Pumps a host app whose button opens the picker and records the result.
  Future<void> pumpHost(
    WidgetTester tester, {
    required Future<Object?> Function(BuildContext) open,
    required void Function(Object?) onResult,
  }) async {
    // Tall surface so all three slot rows + confirm bar are tappable
    // without scrolling the draggable sheet.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () async => onResult(await open(context)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('multi-select mode (BUT-999)', () {
    testWidgets(
      '3 cell taps → confirm shows count and pops all 3 targets for the week',
      (tester) async {
        MultiSlotSelection? result;
        await pumpHost(
          tester,
          open: (context) => showMultiSlotPickerDialog(context),
          onResult: (r) => result = r as MultiSlotSelection?,
        );

        // The cells are the week calendar's plates, not rows in a card.
        expect(find.byType(CalendarCellFrame), findsNWidgets(21));

        // Rows render in MealSlot.values order (lunch, middag, övrigt), so
        // the Nth occurrence of a day label addresses a specific slot row.
        await tester.tap(find.text('mån').at(0)); // (mon, lunch)
        await tester.pump();
        await tester.tap(find.text('tis').at(1)); // (tue, middag)
        await tester.pump();
        await tester.tap(find.text('ons').at(2)); // (wed, övrigt)
        await tester.pump();

        bool ticked(String day, int row) => tester
            .widget<ButleryCheckboxMark>(
              find.descendant(
                of: find.ancestor(
                  of: find.text(day).at(row),
                  matching: find.byType(CalendarCellFrame),
                ),
                matching: find.byType(ButleryCheckboxMark),
              ),
            )
            .checked;
        expect(ticked('mån', 0), isTrue);
        expect(ticked('mån', 1), isFalse);

        expect(
          find.textContaining('(3)'),
          findsOneWidget,
          reason: 'Confirm button must disclose the selection count',
        );

        await tester.tap(find.textContaining('(3)'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.targets, hasLength(3));
        expect(
          result!.targets,
          containsAll(const <SlotTarget>[
            (day: DayOfWeek.mon, slot: MealSlot.lunch),
            (day: DayOfWeek.tue, slot: MealSlot.middag),
            (day: DayOfWeek.wed, slot: MealSlot.ovrigt),
          ]),
        );
        // One save per confirm requires one week per selection.
        expect(result!.weekStart.weekday, DateTime.monday);
      },
    );

    testWidgets('re-tapping a selected cell deselects it', (tester) async {
      MultiSlotSelection? result;
      await pumpHost(
        tester,
        open: (context) => showMultiSlotPickerDialog(context),
        onResult: (r) => result = r as MultiSlotSelection?,
      );

      await tester.tap(find.text('mån').at(0));
      await tester.pump();
      await tester.tap(find.text('tis').at(0));
      await tester.pump();
      await tester.tap(find.text('mån').at(0)); // toggle off
      await tester.pump();

      expect(find.textContaining('(1)'), findsOneWidget);

      await tester.tap(find.textContaining('(1)'));
      await tester.pumpAndSettle();

      expect(result!.targets, const <SlotTarget>[
        (day: DayOfWeek.tue, slot: MealSlot.lunch),
      ]);
    });

    testWidgets('at 200 % text no word is broken in the multi-select '
        'picker', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pumpHost(
        tester,
        open: (context) => showMultiSlotPickerDialog(context),
        onResult: (_) {},
      );
      tester.view.physicalSize = const Size(360, 1600);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(findMidWordBreaks(tester), isEmpty);
    });

    testWidgets('confirm is disabled at zero selections', (tester) async {
      await pumpHost(
        tester,
        open: (context) => showMultiSlotPickerDialog(context),
        onResult: (_) {},
      );

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
      expect(find.text('Lägg till (0)'), findsOneWidget);
    });
  });

  testWidgets('while the week loads: the plate line and what is fetched, '
      'never a spinner (P7-B4, B-18)', (tester) async {
    final gate = Completer<WeeklyMenuPlanRead>();
    when(() => planService.readWeek(any())).thenAnswer((_) => gate.future);
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showSlotPickerDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final l10n = AppLocalizations.of(tester.element(find.byType(PlateLine)));
    expect(find.byType(PlateLine), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text(l10n.loadingWeeklyMenu), findsOneWidget);
    expect(l10n.loadingWeeklyMenu, endsWith(' …'));

    gate.complete(
      WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(
          userId: 'u',
          date: IsoWeekUtils.weekStartOf(DateTime(2026, 9, 28)),
        ),
        readFailed: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PlateLine), findsNothing);
  });

  group('failed read (BUT-1962)', () {
    testWidgets('a week that could not be read shows the refusal and draws NO '
        'placeable cells', (tester) async {
      // Before BUT-1962 this dialog called `getWeek`, which reported a failed
      // read as an empty plan — so the grid rendered a full week of free cells
      // and the user placed a recipe onto a week the app had never read. No
      // cell means no placement.
      when(() => planService.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(
          plan: WeeklyMenuPlan.empty(
            userId: 'u',
            date: IsoWeekUtils.weekStartOf(DateTime(2026, 8, 28)),
          ),
          readFailed: true,
        ),
      );

      await pumpHost(
        tester,
        open: (context) => showSlotPickerDialog(context),
        onResult: (_) {},
      );

      expect(find.text(weeklyPlanReadFailedMessage), findsOneWidget);
      expect(
        find.text('fre'),
        findsNothing,
        reason: 'a slot grid over a week we never read is the whole defect',
      );
    });

    testWidgets('the refusal\'s retry re-reads the week and the grid comes '
        'back', (tester) async {
      // First read fails, second answers.
      var reads = 0;
      when(() => planService.readWeek(any())).thenAnswer((invocation) async {
        final week = IsoWeekUtils.weekStartOf(
          invocation.positionalArguments.single as DateTime,
        );
        reads++;
        return WeeklyMenuPlanRead(
          plan: WeeklyMenuPlan.empty(userId: 'u', date: week),
          readFailed: reads == 1,
        );
      });

      await pumpHost(
        tester,
        open: (context) => showSlotPickerDialog(context),
        onResult: (_) {},
      );
      expect(find.text(weeklyPlanReadFailedMessage), findsOneWidget);

      await tester.tap(find.text('Försök igen'));
      await tester.pumpAndSettle();

      expect(reads, 2, reason: 'the retry must actually re-read the week');
      expect(find.text(weeklyPlanReadFailedMessage), findsNothing);
      expect(
        find.text('fre'),
        findsWidgets,
        reason: 'a successful retry restores the placeable grid',
      );
    });
  });

  testWidgets('a slot cell announces the action and its day once, and can '
      'be activated', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpHost(
      tester,
      open: (context) => showSlotPickerDialog(context),
      onResult: (_) {},
    );

    final cell = find.bySemanticsLabel(RegExp(r'Välj lunch[\s\S]*mån'));
    expect(cell, findsOneWidget);
    final lines = announcedLines(tester, cell);
    expect(
      lines.where((l) => l == 'Välj lunch'),
      hasLength(1),
      reason: '$lines',
    );
    expect(
      lines.where((l) => l.contains('mån')),
      hasLength(1),
      reason: '$lines',
    );
    expectNothingAnnouncedTwice(tester, cell);
    expectActivatable(tester, cell);
    handle.dispose();
  });

  group('single-select mode (BUT-1029 regression)', () {
    testWidgets('one tap pops immediately with the (day, slot) triple', (
      tester,
    ) async {
      SlotSelection? result;
      await pumpHost(
        tester,
        open: (context) => showSlotPickerDialog(context),
        onResult: (r) => result = r as SlotSelection?,
      );

      // No confirm bar in single-select mode.
      expect(find.byType(FilledButton), findsNothing);

      await tester.tap(find.text('fre').at(1)); // (fri, middag)
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.day, DayOfWeek.fri);
      expect(result!.slot, MealSlot.middag);
      expect(
        find.byType(SlotPickerDialog),
        findsNothing,
        reason: 'Single-select must pop on first tap, exactly as before',
      );
    });
  });

  group('BUT-2153: the choice for the rest comes before the write', () {
    const titles = ['Fisksoppa', 'Ärtsoppa', 'Rotsakslåda', 'Ugnspannkaka'];

    int thisWeek() =>
        IsoWeekUtils.isoWeekNumber(IsoWeekUtils.weekStartOf(DateTime.now()));

    Future<SlotSelection? Function()> openAndTapFriday(
      WidgetTester tester,
      List<String> recipeTitles,
    ) async {
      SlotSelection? result;
      await pumpHost(
        tester,
        open: (context) =>
            showSlotPickerDialog(context, recipeTitles: recipeTitles),
        onResult: (r) => result = r as SlotSelection?,
      );
      await tester.tap(find.text('fre').at(1)); // (fri, middag)
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('a run that fits pops at once with nothing to decide', (
      tester,
    ) async {
      final result = await openAndTapFriday(tester, titles.sublist(0, 3));

      expect(result()?.spill, SlotSpill.none);
      expect(find.byType(SlotPickerDialog), findsNothing);
    });

    testWidgets(
      'a run that does not fit stays open, names what does not fit and '
      'numbers the order',
      (tester) async {
        final result = await openAndTapFriday(tester, titles);

        expect(result(), isNull, reason: 'nothing may be written yet');
        expect(find.byType(SlotPickerDialog), findsOneWidget);
        expect(find.text('3 platser, 4 recept'), findsOneWidget);
        expect(
          find.textContaining(
            'Ett recept får inte plats i vecka ${thisWeek()}: Ugnspannkaka.',
          ),
          findsOneWidget,
        );
        for (final n in ['1', '2', '3']) {
          expect(find.text(n), findsOneWidget);
        }
        expect(find.text('4'), findsNothing);
      },
    );

    testWidgets('"Lägg 3 nu, 1 i v." pops with the rest for next week', (
      tester,
    ) async {
      final result = await openAndTapFriday(tester, titles);

      await tester.tap(find.textContaining('Lägg 3 nu, 1 i vecka '));
      await tester.pumpAndSettle();

      expect(result()?.day, DayOfWeek.fri);
      expect(result()?.spill, SlotSpill.nextWeek);
    });

    testWidgets('"Lägg bara de 3" pops with the rest left out', (
      tester,
    ) async {
      final result = await openAndTapFriday(tester, titles);

      await tester.tap(find.text('Lägg bara de 3'));
      await tester.pumpAndSettle();

      expect(result()?.spill, SlotSpill.dropRest);
    });

    testWidgets('"Välj fler platser" closes the panel and lets the user '
        'start earlier', (tester) async {
      final result = await openAndTapFriday(tester, titles);

      await tester.tap(find.text('Välj fler platser'));
      await tester.pumpAndSettle();
      expect(find.text('3 platser, 4 recept'), findsNothing);

      await tester.tap(find.text('mån').at(1)); // (mon, middag)
      await tester.pumpAndSettle();

      expect(result()?.day, DayOfWeek.mon);
      expect(result()?.spill, SlotSpill.none);
    });

    void occupyMiddag(List<DayOfWeek> days) {
      when(() => planService.readWeek(any())).thenAnswer((invocation) async {
        final empty = WeeklyMenuPlan.empty(
          userId: 'u',
          date: IsoWeekUtils.weekStartOf(
            invocation.positionalArguments.single as DateTime,
          ),
        );
        return WeeklyMenuPlanRead(
          plan: empty.copyWith(
            entries: [
              for (final d in days)
                WeeklyMenuPlanEntry(
                  id: 'e-${d.name}',
                  day: d,
                  slot: MealSlot.middag,
                  recipeId: 'busy',
                  recipeTitle: 'Upptagen',
                ),
            ],
          ),
          readFailed: false,
        );
      });
    }

    test('freeDaysFrom skips taken cells, as bulkAssignRecipes does', () {
      final plan =
          WeeklyMenuPlan.empty(
            userId: 'u',
            date: DateTime(2026, 10, 5),
          ).copyWith(
            entries: const [
              WeeklyMenuPlanEntry(
                id: 'e',
                day: DayOfWeek.sat,
                slot: MealSlot.middag,
                recipeId: 'busy',
                recipeTitle: 'Upptagen',
              ),
            ],
          );

      expect(
        SlotPickerDialog.freeDaysFrom(plan, DayOfWeek.thu, MealSlot.middag),
        [DayOfWeek.thu, DayOfWeek.fri, DayOfWeek.sun],
      );
    });

    testWidgets('a start with no free day left offers only next week and '
        'choosing again', (tester) async {
      occupyMiddag([DayOfWeek.fri, DayOfWeek.sat, DayOfWeek.sun]);
      final result = await openAndTapFriday(tester, titles.sublist(0, 2));

      expect(find.text('Inga lediga platser, 2 recept'), findsOneWidget);
      expect(find.textContaining('Lägg bara'), findsNothing);

      await tester.tap(find.textContaining('Lägg alla i vecka '));
      await tester.pumpAndSettle();

      expect(result()?.spill, SlotSpill.nextWeek);
    });

    testWidgets('one free day reads "Lägg bara det första"', (tester) async {
      occupyMiddag([DayOfWeek.sat, DayOfWeek.sun]);
      final result = await openAndTapFriday(tester, titles.sublist(0, 2));

      expect(find.text('En plats, 2 recept'), findsOneWidget);
      await tester.tap(find.text('Lägg bara det första'));
      await tester.pumpAndSettle();

      expect(result()?.spill, SlotSpill.dropRest);
    });

    testWidgets('at 200 % text the panel buttons grow instead of clipping', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await openAndTapFriday(tester, titles);
      tester.view.physicalSize = const Size(360, 1600);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final button = find.ancestor(
        of: find.text('Lägg bara de 3'),
        matching: find.byType(ConstrainedBox),
      );
      expect(
        tester.getSize(button.first).height,
        greaterThan(AppDimensions.minTouchTarget),
      );
    });

    testWidgets('at 200 % text an occupied cell grows past its floor', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      occupyMiddag([DayOfWeek.mon]);
      await pumpHost(
        tester,
        open: (context) => showSlotPickerDialog(context, recipeTitles: titles),
        onResult: (_) {},
      );
      tester.view.physicalSize = const Size(360, 1600);
      await tester.pumpAndSettle();

      final cell = find
          .ancestor(of: find.text('Upptagen'), matching: find.byType(InkWell))
          .first;
      expect(
        tester.getSize(cell).height,
        greaterThan(AppDimensions.minTouchTarget + AppDimensions.space16),
      );
    });

    testWidgets('on a short screen the panel scrolls instead of overflowing', (
      tester,
    ) async {
      await openAndTapFriday(tester, titles);
      tester.view.physicalSize = const Size(360, 640);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.dragUntilVisible(
        find.text('Lägg bara de 3'),
        find.byType(SlotSpillPanel),
        const Offset(0, -40),
      );
      expect(find.text('Lägg bara de 3').hitTestable(), findsOneWidget);
    });

    testWidgets('övrigt takes any number in one cell, so it never asks', (
      tester,
    ) async {
      SlotSelection? result;
      await pumpHost(
        tester,
        open: (context) => showSlotPickerDialog(context, recipeTitles: titles),
        onResult: (r) => result = r as SlotSelection?,
      );
      await tester.tap(find.text('sön').at(2)); // (sun, övrigt)
      await tester.pumpAndSettle();

      expect(result?.slot, MealSlot.ovrigt);
      expect(result?.spill, SlotSpill.none);
    });
  });

  // BUT-2205: the cell's own fill used to sit above the ink layer, so a
  // pressed cell showed nothing.
  testWidgets('a pressed empty cell shows surface.raised, a pressed '
      'selected cell the step on raised', (tester) async {
    await pumpHost(
      tester,
      open: (context) => showMultiSlotPickerDialog(context),
      onResult: (_) {},
    );
    final empty = find.text('tis').at(0);
    final theme = Theme.of(tester.element(empty));
    expect(pressIsCovered(tester, empty), isFalse);
    expect(borderIsAbovePress(tester, empty), isTrue);
    final gesture = await holdPress(tester, empty);
    expect(
      paintsInkFill(tester, empty, theme.colorScheme.surfaceContainerHighest),
      isTrue,
    );
    await gesture.cancel();
    await tester.pumpAndSettle();

    final chosen = find.text('mån').at(0);
    await tester.tap(chosen);
    await tester.pumpAndSettle();
    expect(pressIsCovered(tester, chosen), isFalse);
    expect(borderIsAbovePress(tester, chosen), isTrue);
    final chosenGesture = await holdPress(tester, chosen);
    expect(
      paintsInkFill(
        tester,
        chosen,
        ModeColors.of(theme.brightness).pressedOnRaised,
      ),
      isTrue,
    );
    await chosenGesture.cancel();
  });
}
