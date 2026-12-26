/// Intent: "Börja laga" on Hem carries the week dish's swaps into cooking
/// mode. Without them the dish is cooked as the recipe is written (BUT-2488).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/hem/hem_tonight_card.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../golden_linux/golden_hosts.dart';
import 'state_harness.dart';
import 'state_host.dart';
import 'state_hosts.dart';
import 'state_runner.dart';

class _MockPlans extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

const _swap = EntryVariant(
  kind: EntryVariantKind.swap,
  ingredientIndex: 0,
  lineHash: '0123456789abcdef',
  chosen: '1 röd lök',
);

void main() {
  setUpAll(registerHostFallbacks);

  testWidgets('"Börja laga" opens cooking mode with the dish\'s swaps', (
    tester,
  ) async {
    await atFixedClock(tester, now: goldenNow, () async {
      setStateSurface(tester, size: stateSurface);
      final env = await StateEnvironment.setUp(online: true);
      final ctx = HostContext(env, Brightness.light);
      final home = await minaReceptHost.build(ctx);
      final plans = _MockPlans();
      final week =
          WeeklyMenuPlan.empty(
            userId: 'test-user-123',
            date: goldenNow,
          ).copyWith(
            entries: [
              WeeklyMenuPlanEntry.create(
                day: DayOfWeek.thu,
                slot: MealSlot.middag,
                recipeId: 'r1',
                recipeTitle: 'Krämig svamppasta med timjan',
              ).copyWith(variants: const [_swap]),
            ],
          );
      when(() => plans.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: week, readFailed: false),
      );
      TestServiceLocator.registerMock<WeeklyMenuPlanService>(plans);

      Object? cookingArguments;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv', 'SE'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme,
          home: home,
          onGenerateRoute: (settings) {
            if (settings.name == Routes.cookingMode) {
              cookingArguments = settings.arguments;
            }
            return MaterialPageRoute<Object?>(
              settings: settings,
              builder: (_) => const SizedBox(),
            );
          },
        ),
      );
      // Past the view's 1.5 s delayed social load.
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.byKey(HemTonightCard.startCookingKey));
      await tester.pump();

      expect((cookingArguments! as Map)['weekVariants'], const [_swap]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(ctx.closing);
      for (final dispose in ctx.disposers.reversed) {
        dispose();
      }
      await env.tearDown();
    });
  });
}
