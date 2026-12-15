/// Meny M1 and A: the dark top with the wish field over its edge, the tabs
/// with the saffron bar, and the field opened into its box.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:provider/provider.dart';

import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/menu/veckomeny_wish_top.dart';

import 'veckomeny_flow_harness.dart';

final _sv = AppLocalizationsSv();
const _wishButton = ValueKey('test-veckomeny-wish-generate');
final _scrim = find.byKey(const ValueKey('veckomeny-wish-scrim'));

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
  });

  tearDown(() => h.tearDown());

  Future<void> open(WidgetTester tester) =>
      withClock(Clock.fixed(flowMonday), () async {
        await h.pump(tester);
        await tester.pumpAndSettle();
      });

  String fieldText(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField).first).controller!.text;

  testWidgetsOnMonday('the tabs draw a saffron bar under the chosen tab only', (
    tester,
  ) async {
    await open(tester);

    final saffron = AppModeColors.actionPrimary(Brightness.light);
    final bars = find.descendant(
      of: find.byType(VeckomenyViewModeToggle),
      matching: find.byWidgetPredicate((w) {
        if (w is! Container) return false;
        final d = w.decoration;
        return d is BoxDecoration &&
            d.border is Border &&
            (d.border! as Border).bottom.color == saffron;
      }),
    );
    expect(bars, findsOneWidget);
    expect(find.text(_sv.weeklyMenuToggleCalendar), findsOneWidget);
    expect(find.text(_sv.weeklyMenuToggleList), findsOneWidget);
  });

  testWidgetsOnMonday('shut, the title and week line sit on the ink and the '
      'field is not a box', (tester) async {
    await open(tester);

    expect(find.text(_sv.menuWeek), findsOneWidget);
    expect(find.byType(VeckomenyWishTop), findsOneWidget);
    expect(_scrim, findsNothing);
    expect(find.text('FÄRDIGA ÖNSKEMÅL'), findsNothing);
    final bar = tester.widget<Material>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('butleryTopBar.title')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(
      bar.color,
      Theme.of(tester.element(find.byType(Scaffold))).colorScheme.primary,
    );
  });

  testWidgetsOnMonday('a tap on the field opens the box with the chips, the '
      'scrim and the button', (tester) async {
    await open(tester);
    await h.openWish(tester);

    expect(
      tester
          .widget<TextField>(find.byType(TextField).first)
          .focusNode!
          .hasFocus,
      isTrue,
      reason: 'the field keeps its focus when it moves into the box',
    );
    expect(find.text(_sv.menuPromptQuestion), findsOneWidget);
    expect(find.text('FÄRDIGA ÖNSKEMÅL'), findsOneWidget);
    expect(_scrim, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(_wishButton),
        matching: find.text(_sv.menuGenerate),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('test-veckomeny-generate')), findsNothing);
  });

  testWidgetsOnMonday('opening the box keeps the week that was browsed to', (
    tester,
  ) async {
    await open(tester);
    final calendar = Provider.of<WeeklyMenuPlanViewModel>(
      tester.element(find.byType(TextField).first),
      listen: false,
    );
    await calendar.nextWeek();
    await tester.pumpAndSettle();
    final browsed = calendar.currentWeekStart;

    await h.openWish(tester);
    await tester.tap(_scrim);
    await tester.pumpAndSettle();

    expect(calendar.currentWeekStart, browsed);
  });

  testWidgetsOnMonday('a snackbar does not cover the box button', (
    tester,
  ) async {
    await open(tester);
    await h.openWish(tester);
    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold).first),
    ).showSnackBar(const SnackBar(content: Text('Kvitto')));
    await tester.pumpAndSettle();

    final button = tester.getCenter(find.byKey(_wishButton));
    final snack = tester.getRect(find.byType(SnackBar));
    expect(snack.contains(button), isFalse);
  });

  testWidgetsOnMonday('a chip fills the field and the box stays open', (
    tester,
  ) async {
    await open(tester);
    await h.openWish(tester);
    await h.tapChip(tester, find.text('Snabb vecka'));
    await tester.pumpAndSettle();

    expect(fieldText(tester), '7 middagar snabba');
    expect(_scrim, findsOneWidget);
    expect(h.menu.generations, 0);
  });

  testWidgetsOnMonday('a tap on the scrim closes the box and keeps the text', (
    tester,
  ) async {
    await open(tester);
    await h.openWish(tester);
    await tester.enterText(find.byType(TextField).first, '3 middagar');
    await tester.pump();

    await tester.tap(_scrim);
    await tester.pumpAndSettle();

    expect(_scrim, findsNothing);
    expect(find.text('FÄRDIGA ÖNSKEMÅL'), findsNothing);
    expect(find.text(_sv.menuWeek), findsOneWidget);
    expect(fieldText(tester), '3 middagar');
  });

  testWidgetsOnMonday('Avbryt and the back button close the box', (
    tester,
  ) async {
    await open(tester);
    await h.openWish(tester);
    await tester.tap(find.byKey(const ValueKey('veckomeny-wish-cancel')));
    await tester.pumpAndSettle();
    expect(_scrim, findsNothing);

    await h.openWish(tester);
    expect(_scrim, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_scrim, findsNothing);
  });

  testWidgetsOnMonday('the box button starts the same run as the footer '
      'button did', (tester) async {
    h.menu.next = {
      'Middag': [flowDinner(1)],
    };
    await open(tester);
    await h.openWish(tester);
    await tester.tap(h.generateButton);
    await tester.pumpAndSettle();

    expect(h.menu.generations, 1);
    expect(_scrim, findsNothing);
  });

  testWidgetsOnMonday('a full week names the box button "Börja planera om"', (
    tester,
  ) async {
    h.seedWeek(7);
    await open(tester);
    await h.openWish(tester);

    expect(
      find.descendant(
        of: find.byKey(_wishButton),
        matching: find.text(_sv.menuReplanButton),
      ),
      findsOneWidget,
    );
  });

  testWidgetsOnMonday('offline the box button is off, the reason shows once '
      'and a tap starts nothing', (tester) async {
    await open(tester);
    await h.openWish(tester);
    expect(
      find.byKey(VeckomenyOfflineReason.reasonKey),
      findsNothing,
      reason: 'control: online shows no reason',
    );
    final button = find.descendant(
      of: find.byKey(_wishButton),
      matching: find.byType(HeroButton),
    );
    expect(tester.widget<HeroButton>(button).onPressed, isNotNull);

    h.connectivity.set(online: false);
    await tester.pumpAndSettle();

    expect(find.byKey(VeckomenyOfflineReason.reasonKey), findsOneWidget);
    expect(tester.widget<HeroButton>(button).onPressed, isNull);
    await tester.tap(button, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(h.menu.generations, 0);
  });

  for (final scale in [1.2, 2.0]) {
    testWidgets('shut and opened do not overflow at text scale $scale', (
      tester,
    ) async {
      await withClock(Clock.fixed(flowMonday), () async {
        await h.pump(tester);
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final reported = <String>[];
        final previous = FlutterError.onError;
        addTearDown(() => FlutterError.onError = previous);
        FlutterError.onError = (details) => reported.add(details.toString());
        await tester.pumpAndSettle();
        await h.openWish(tester);
        tester.view.viewInsets = const FakeViewPadding(bottom: 250);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(reported.where((r) => r.contains('overflowed')), isEmpty);
        final button = tester.getRect(find.byKey(_wishButton));
        expect(button.height, greaterThanOrEqualTo(48));
        expect(button.bottom, lessThanOrEqualTo(568 - 250));
      });
    });
  }
}
