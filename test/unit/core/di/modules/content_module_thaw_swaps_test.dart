/// BUT-2488: the thaw reminder names a dinner's ingredients with the week
/// dish's swaps made, through the planner the content module builds.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';
import 'package:butlery/services/notifications/thaw_reminder_schedule.dart';
import 'package:butlery/services/notifications/thaw_reminder_sync.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/models/user_profile.dart';

import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/own_recipes_only.dart';

class _Reminders extends Mock implements LocalReminderService {}

class _Flags extends Mock implements FeatureFlagService {}

class _Plans extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _Pantry extends Mock implements PantryService {}

class _Recipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _Profile extends Mock implements UserProfile {}

const _uid = 'u1';
// A Monday morning.
final _now = DateTime(2026, 12, 21, 9);

void main() {
  test('a freezer item is asked for only when the swapped dish needs '
      'it', () async {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Europe/Stockholm'));
    SharedPreferences.setMockInitialValues({});
    final container = GetIt.asNewInstance();
    addTearDown(container.reset);
    await ContentModule().configure(container);

    void use<T extends Object>(T instance) {
      if (container.isRegistered<T>()) container.unregister<T>();
      container.registerSingleton<T>(instance);
    }

    final reminders = _Reminders();
    final queued = <List<ThawReminderSlot>>[];
    when(() => reminders.isSupported).thenReturn(true);
    when(reminders.ensureReady).thenAnswer((_) async {});
    when(() => reminders.scheduleThaw(any(), any())).thenAnswer((inv) async {
      queued.add(inv.positionalArguments[1] as List<ThawReminderSlot>);
    });
    final flags = _Flags();
    when(
      () => flags.isEnabled(FeatureFlags.enableThawReminder),
    ).thenReturn(true);
    final users = MockUserService();
    final profile = _Profile();
    when(() => profile.uid).thenReturn(_uid);
    when(() => users.currentUserProfile).thenReturn(profile);
    final pantry = _Pantry();
    when(() => pantry.getAll(_uid)).thenAnswer(
      (_) async => [
        PantryItem(
          id: 'p',
          ingredientName: 'kycklingfilé',
          quantity: 1,
          unit: 'st',
          location: PantryLocation.freezer,
          addedAt: DateTime(2026, 12),
        ),
      ],
    );
    final quorn = RecipeFactory.build(
      id: 'r1',
      ingredients: const ['500 g quorn'],
    );
    final recipes = _Recipes();
    when(() => recipes.getRecipeById('r1')).thenReturn(quorn);
    var variants = const <EntryVariant>[];
    final plans = _Plans();
    registerFallbackValue(DateTime(2026));
    when(() => plans.readWeek(any())).thenAnswer((inv) async {
      final monday = inv.positionalArguments.first as DateTime;
      return WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(userId: _uid, date: monday).copyWith(
          entries: [
            if (monday.day == 21)
              WeeklyMenuPlanEntry(
                id: 'e1',
                day: DayOfWeek.thu,
                slot: MealSlot.middag,
                recipeId: 'r1',
                recipeTitle: 'Gryta',
                variants: variants,
              ),
          ],
        ),
        readFailed: false,
      );
    });
    use<LocalReminderService>(reminders);
    use<FeatureFlagService>(flags);
    use<UserService>(users);
    use<PantryService>(pantry);
    use<UnifiedRecipeService>(recipes);
    use<WeeklyMenuPlanService>(plans);
    await const ReminderSettingsStore().write(
      _uid,
      const ReminderSettings(thawEnabled: true),
    );

    final sync = container<ThawReminderSync>();
    Future<List<ThawReminderSlot>> run() async {
      await withClock(Clock.fixed(_now), () => sync.sync(_uid, force: true));
      return queued.last;
    }

    expect(await run(), isEmpty, reason: 'premise: quorn needs no thawing');
    variants = [
      EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf('500 g quorn'),
        chosen: '500 g kycklingfilé',
      ),
    ];

    expect((await run()).map((s) => s.freezerItem), ['kycklingfilé']);
  });
}
