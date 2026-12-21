/// The week menu for an account that cannot edit the household week
/// (BUT-2561 del 2c): it reads the week as a list or a calendar, and is
/// offered nothing that writes it.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/veckomeny_prompt_row.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

import 'veckomeny_flow_harness.dart';

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    h.seedWeek(2);
    final id = h.repository.plans.keys.single;
    final plan = h.repository.plans[id]!;
    h.repository.plans[id] = WeeklyMenuPlan(
      id: plan.id,
      userId: plan.userId,
      weekStartDate: plan.weekStartDate,
      entries: plan.entries,
      createdAt: plan.createdAt,
      updatedAt: plan.updatedAt,
      householdId: 'hh1',
    );
  });

  tearDown(() => h.tearDown());

  // The view builds its own household view model from the signed-in
  // profile, so the account's age decides who can edit.
  Future<void> open(WidgetTester tester, {required bool adult}) =>
      withClock(Clock.fixed(flowMonday), () async {
        if (!adult) {
          h.wishProfile.profile = h.wishProfile.profile.copyWith(
            isMinor: true,
          );
        }
        await h.pump(tester);
        await tester.pumpAndSettle();
      });

  Future<void> openRootMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
  }

  testWidgets('a teen gets the Lista/Kalender toggle but not the prompt or '
      '"Börja planera om", and Lista draws the week without a handle', (
    tester,
  ) async {
    await open(tester, adult: false);

    expect(find.byType(VeckomenyViewModeToggle), findsOneWidget);
    expect(find.byType(VeckomenyPromptRow), findsNothing);
    expect(find.byKey(const ValueKey('veckomeny-replan')), findsNothing);

    await tester.tap(find.text('Lista'));
    await tester.pumpAndSettle();

    expect(find.byType(WeekMealList), findsOneWidget);
    expect(find.text('Sparad 0'), findsOneWidget);
    expect(find.byIcon(ButleryIcons.drag), findsNothing);
  });

  testWidgets('an adult has the prompt, "Börja planera om" and a handle in '
      'Lista', (tester) async {
    await open(tester, adult: true);

    expect(find.byType(VeckomenyPromptRow), findsOneWidget);
    expect(find.byKey(const ValueKey('veckomeny-replan')), findsOneWidget);
    await tester.tap(find.text('Lista'));
    await tester.pumpAndSettle();

    expect(find.byIcon(ButleryIcons.drag), findsWidgets);
  });

  testWidgets('a teen\'s root menu has no "Fasta dagar" and no "Spara '
      'veckan"', (tester) async {
    await open(tester, adult: false);
    await openRootMenu(tester);
    expect(find.text('Fasta dagar'), findsNothing);
    expect(find.text('Spara veckan'), findsNothing);
  });

  testWidgets('a teen\'s root menu still offers "Jag är bortrest"', (
    tester,
  ) async {
    await open(tester, adult: false);
    await openRootMenu(tester);
    expect(find.text('Jag är bortrest'), findsOneWidget);
  });

  testWidgets('an adult\'s root menu offers "Jag är bortrest" on a household '
      'week', (tester) async {
    await open(tester, adult: true);
    await openRootMenu(tester);
    expect(find.text('Jag är bortrest'), findsOneWidget);
  });

  testWidgets('an adult\'s root menu offers "Fasta dagar" and "Spara '
      'veckan"', (tester) async {
    await open(tester, adult: true);
    await openRootMenu(tester);
    expect(find.text('Fasta dagar'), findsOneWidget);
    expect(find.text('Spara veckan'), findsOneWidget);
  });
}
