/// The "Flytta" picker offers the seven days and Lunch/Middag/Övrigt, keeps
/// its button off until the target differs, and hands the chosen slot back.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';

void main() {
  testWidgets('offers seven days and three meals, and moves only to a new '
      'target', (tester) async {
    BoxSlot? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showModalBottomSheet(
                context: context,
                builder: (_) => const MovePickerSheet(
                  title: 'Soppa',
                  from: (day: DayOfWeek.mon, slot: MealSlot.middag),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(ButleryChoiceChip), findsNWidgets(7 + 3));
    final confirm = find.text('Flytta');
    final pressable = find.ancestor(
      of: confirm,
      matching: find.byType(AnimatedPressable),
    );
    expect(
      tester.widget<AnimatedPressable>(pressable).enabled,
      isFalse,
      reason: 'the start slot is not a move',
    );

    await tester.tap(find.text(DayOfWeek.fri.displayLabel));
    await tester.pump();
    await tester.tap(find.text('Lunch'));
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(result, (day: DayOfWeek.fri, slot: MealSlot.lunch));
  });
}
