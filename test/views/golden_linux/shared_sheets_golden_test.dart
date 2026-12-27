/// Goldens for the sheets and dialogs many views share, light and dark on a
/// 360 dp phone, each opened through its public opener over a plain paper
/// page.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/own_recipe_link.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/moderation/moderation_appeals_service.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';
import 'package:butlery/views/admin/moderator_link_close_sheet.dart';
import 'package:butlery/views/mina_recept/recipe_actions_sheet.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';
import 'package:butlery/widgets/common/dialogs/slot_picker_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/butlery_pickers.dart';
import 'package:butlery/widgets/common/input/labeled_field.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_list_sheet.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/navigation/add_sheet.dart';
import 'package:butlery/widgets/common/share_dialog/share_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/common/universal_share_dialog.dart';
import 'package:butlery/widgets/consent/usually_free_sheet.dart';
import 'package:butlery/widgets/menu/adapt/adapt_recipe_sheet.dart';
import 'package:butlery/widgets/menu/adapt/by_food_sheet.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_sheet.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';
import 'package:butlery/widgets/menu/party/party_day_sheet.dart';
import 'package:butlery/widgets/menu/party/party_needs_sheet.dart';
import 'package:butlery/widgets/menu/shopping_merge_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_link_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_share_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/factories/user_profile_factory.dart';
import '../../widget/menu/adapt/adapt_harness.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockAppeals extends Mock implements ModerationAppealsService {}

class _NoAdaptations extends Mock implements DishAdaptations {}

final _sauce = RecipeFactory.build(
  id: 'r-sauce',
  ingredients: const ['2 dl vispgrädde'],
);

class _MockWeekViewModel extends Mock implements WeeklyMenuPlanViewModel {}

class _MockLinks extends Mock implements OwnRecipeLinkService {}

class _MockShare extends Mock implements ShareService {}

class _MockShareViewModel extends Mock
    implements UniversalShareDialogViewModel {}

/// A week that has passed, so no picture depends on today.
final _now = DateTime(2025, 3, 12, 10);

/// A week of one dish: pasta, milk and salt are at home, the onion is not.
final _weekSource = MenuShoppingListGenerator.sourceForMenu({
  'Middag': [
    Recipe(
      core: RecipeCore(
        id: 'r1',
        title: 'Krämig pasta',
        description: '',
        ingredients: const ['pasta', 'mjölk', 'salt', 'gul lök'],
        structuredIngredients: const [
          RecipeIngredient(amount: 400, unit: 'g', name: 'pasta', raw: 'pasta'),
          RecipeIngredient(amount: 2, unit: 'dl', name: 'mjölk', raw: 'mjölk'),
          RecipeIngredient(amount: 1, unit: 'tsk', name: 'salt', raw: 'salt'),
          RecipeIngredient(
            amount: 1,
            unit: 'st',
            name: 'gul lök',
            raw: 'gul lök',
          ),
        ],
        instructions: const ['Koka.'],
        mealType: 'Middag',
      ),
      type: RecipeType.personal,
    ),
  ],
}, _now);

final _atHome = [
  PantryItem(
    id: 'p1',
    ingredientName: 'pasta',
    quantity: 1,
    unit: 'kg',
    location: PantryLocation.pantry,
    addedAt: DateTime(2025, 3, 1),
  ),
  PantryItem(
    id: 'p2',
    ingredientName: 'mjölk',
    quantity: 1,
    unit: 'l',
    location: PantryLocation.fridge,
    addedAt: DateTime(2025, 3, 11),
  ),
  PantryItem(
    id: 'p3',
    ingredientName: 'salt',
    quantity: null,
    unit: '',
    location: PantryLocation.spiceRack,
    addedAt: DateTime(2025, 1, 1),
    isStaple: true,
  ),
];

/// What one picture puts on the page, and how it opens the surface.
class _Shot {
  const _Shot(this.name, {this.open, this.page, this.reach});

  final String name;

  /// Calls a public opener with a context on the page.
  final Future<Object?> Function(BuildContext context)? open;

  /// What the page holds, when the surface opens from a control on it.
  final Widget? page;

  /// Taps that control, or works the open surface.
  final Future<void> Function(WidgetTester tester)? reach;
}

final _shots = <_Shot>[
  _Shot(
    'ark_meny',
    page: Align(
      alignment: Alignment.topRight,
      child: ButleryMenu<int>(
        semanticLabel: 'Fler val',
        onSelected: (_) {},
        choices: const [
          ButleryMenuChoice(
            value: 1,
            label: 'Byt namn',
            icon: ButleryIcons.pencil,
          ),
          ButleryMenuChoice(value: 2, label: 'Dela', icon: ButleryIcons.share2),
          ButleryMenuChoice(
            value: 3,
            label: 'Kopiera listan',
            icon: ButleryIcons.copy,
          ),
          ButleryMenuChoice(
            value: 4,
            label: 'Radera listan',
            icon: ButleryIcons.trash2,
            danger: true,
            dividerBefore: true,
          ),
        ],
      ),
    ),
    reach: (tester) => tester.tap(find.byType(IconButton)),
  ),
  _Shot(
    'ark_val',
    open: (context) => showButleryChoiceSheet<int>(
      context,
      title: 'Sortera recept',
      selected: 2,
      options: const [
        (1, 'Namn'),
        (2, 'Senast tillagda'),
        (3, 'Senast lagade'),
        (4, 'Högst betyg'),
      ],
    ),
  ),
  _Shot(
    'ark_lista',
    open: (context) => showButleryListSheet<void>(
      context,
      title: 'Familjen Lindqvist',
      rows: (_) => [
        ButleryListRow(
          label: 'Fäst konversationen',
          leading: ButleryIcons.pin,
          onTap: () {},
        ),
        ButleryListRow(
          label: 'Arkivera',
          leading: ButleryIcons.archive,
          onTap: () {},
        ),
        ButleryListRow(
          label: 'Markera som läst',
          leading: ButleryIcons.check,
          onTap: () {},
        ),
      ],
    ),
  ),
  const _Shot('ark_plus', open: showButleryAddSheet),
  _Shot(
    'ark_formular',
    open: (context) => showButlerySheet<void>(
      context: context,
      builder: (context) => ButlerySheetFrame(
        title: 'Lägg till vara',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppDimensions.space12,
          children: [
            LabeledField(
              label: 'Anteckning',
              child: TextFormField(
                decoration: const InputDecoration(
                  hintText: 'Till exempel märke',
                ),
              ),
            ),
            LabeledField(
              label: 'Vara',
              child: TextFormField(initialValue: 'Krossade tomater'),
            ),
            LabeledField(
              label: 'Antal',
              child: TextFormField(
                initialValue: 'två',
                decoration: const InputDecoration(
                  errorText: 'Skriv antalet med siffror',
                ),
              ),
            ),
            ActionButtons.primaryButton(
              context,
              label: 'Lägg till',
              isExpanded: true,
              onPressed: () {},
            ),
          ],
        ),
      ),
    ),
  ),
  _Shot(
    'ark_byt_vara',
    open: (context) => showByFoodSheet(
      context,
      vm: AdaptDishViewModel(
        recipe: _sauce,
        variants: const [],
        adaptations: _NoAdaptations(),
        avoided: () async => UserAllergenPreferences.none,
        pantry: () async => const [],
        search: (_) async => const [],
      ),
      row: const SwappableRow(
        index: 0,
        food: 'vispgrädde',
        row: '2 dl vispgrädde',
        options: [
          SwapOption(
            name: 'havregrädde',
            row: '2 dl havregrädde',
            atHome: true,
          ),
          SwapOption(name: 'sojagrädde', row: '2 dl sojagrädde'),
        ],
      ),
    ),
  ),
  _Shot(
    'ark_anpassa_recept',
    open: (context) {
      final vm = AdaptDishViewModel(
        recipe: dish(),
        variants: const [],
        adaptations: FakeAdaptations(),
        avoided: () async => UserAllergenPreferences.none,
        pantry: () async => const [],
        search: (_) async => const [],
      );
      unawaited(vm.load());
      return showButlerySheet<void>(
        context: context,
        builder: (_) => AdaptRecipeSheet(title: 'Lasagne', vm: vm),
      );
    },
  ),
  _Shot(
    'ark_ratt_i_veckan',
    open: (context) {
      final vm = AdaptDishViewModel(
        recipe: dish(),
        variants: const [],
        adaptations: FakeAdaptations(),
        avoided: () async => UserAllergenPreferences.none,
        pantry: () async => const [],
        search: (_) async => const [],
      );
      unawaited(vm.load());
      return showButlerySheet<void>(
        context: context,
        builder: (_) => DishSheet(
          title: 'Lasagne',
          subtitle: 'Tors · Middag · 4 äter',
          showWhoEats: true,
          adapt: vm,
          loadSuggestions: () async => SwapOffer([
            RecipeFactory.build(id: 'pasta', title: 'Krämig pasta'),
          ]),
        ),
      );
    },
  ),
  _Shot(
    'ark_datum',
    open: (context) => showButleryDatePicker(
      context,
      title: 'Bäst före',
      initialDate: DateTime(2025, 3, 14),
      firstDate: DateTime(2025),
      lastDate: DateTime(2025, 12, 31),
    ),
  ),
  _Shot(
    'ruta_tid',
    open: (context) => showButleryTimePicker(
      context,
      initialTime: const TimeOfDay(hour: 17, minute: 30),
      keyboardIcon: const Icon(Icons.keyboard),
      dialIcon: const Icon(Icons.schedule),
    ),
  ),
  _Shot(
    'ruta_bekrafta',
    open: (context) => ConfirmationDialog.show(
      context,
      title: 'Lämna gruppen?',
      message: 'Du ser inte längre gruppens recept och meddelanden.',
      primaryActionText: 'Lämna gruppen',
    ),
  ),
  _Shot(
    'ruta_radera',
    open: (context) => ConfirmationDialogs.showDestructiveConfirmationDialog(
      context,
      title: 'Radera receptet?',
      message: 'Pannkakor med lingon tas bort från Mina recept.',
      confirmText: 'Radera receptet',
    ),
  ),
  _Shot(
    'ruta_text',
    open: (context) => ConfirmationDialogs.showTextInputDialog(
      context,
      title: 'Byt namn på listan',
      initialValue: 'Helghandling',
      confirmText: 'Spara namnet',
    ),
  ),
  const _Shot(
    'ruta_rullgardin',
    page: Align(
      alignment: Alignment.topCenter,
      child: _Dropdown(),
    ),
    reach: _openDropdown,
  ),
  const _Shot('ark_dagval', open: showSlotPickerDialog),
  const _Shot('ark_dagval_flera', open: showMultiSlotPickerDialog),
  _Shot(
    'ark_receptmeny',
    open: (context) => showRecipeActionsSheet(
      context,
      title: 'Krämig tomatsoppa med vita bönor',
    ),
  ),
  _Shot(
    'ark_vilka_ater',
    open: (context) => showEatersSheet(
      context,
      roster: const [
        HouseholdRosterMember(
          memberId: 'a',
          type: HouseholdMemberType.user,
          displayName: 'Malin',
          isMinor: false,
        ),
        HouseholdRosterMember(
          memberId: 'b',
          type: HouseholdMemberType.profile,
          displayName: 'Ester',
          isMinor: true,
        ),
        HouseholdRosterMember(
          memberId: 'c',
          type: HouseholdMemberType.profile,
          displayName: 'Olle',
          isMinor: true,
        ),
      ],
      subtitle: 'Middag på onsdag · Köttbullar med potatismos',
      presentIds: const ['a', 'b'],
      count: null,
      perMealAllergens: true,
      offerRecipe: true,
    ),
  ),
  _Shot(
    'ark_rester',
    open: (context) {
      final week = _MockWeekViewModel();
      when(() => week.leftoverEvening(DayOfWeek.wed)).thenReturn(
        LeftoverEveningView(
          day: DayOfWeek.wed,
          fromDay: DayOfWeek.mon,
          portions: 4,
          reason: LeftoverDinner.suggested,
          verdict: LunchboxVerdict.safe,
          dish: const WeeklyMenuPlanEntry(
            id: 'e1',
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
            recipeId: 'r1',
            recipeTitle: 'Linsgryta',
          ),
          recipe: RecipeFactory.build(id: 'r1', title: 'Linsgryta'),
        ),
      );
      return showLeftoverEveningActions(
        context,
        vm: week,
        day: DayOfWeek.wed,
        openRecipe: (_) {},
      );
    },
  ),
  _Shot(
    'ark_till_inkopslistan',
    open: (context) {
      final pantry = MenuShoppingPantry.read(_atHome);
      return showShoppingMergeSheet(
        context,
        source: _weekSource,
        pantry: pantry,
        retryPantry: () async => pantry,
      );
    },
    reach: (tester) =>
        tester.tap(find.byKey(ShoppingMergeSheet.ranOutKey('pasta'))),
  ),
  _Shot(
    'ark_dela',
    open: (context) {
      final viewModel = _MockShareViewModel();
      when(() => viewModel.isSharing).thenReturn(false);
      when(() => viewModel.hasError).thenReturn(false);
      return showUniversalShareSheet(
        context,
        builder: (_) => UniversalShareDialog.recipe(
          recipe: RecipeFactory.build(
            id: 'r1',
            title: 'Mormors köttbullar',
            portions: 4,
          ),
          viewModel: viewModel,
          availableFriends: [
            for (final (uid, name) in [
              ('f1', 'Erik Eriksson'),
              ('f2', 'Maria Andersson'),
            ])
              UserProfileFactory.build(uid: uid, displayName: name),
          ],
        ),
      );
    },
  ),
  _Shot(
    'ark_dela_recept',
    open: (context) => showRecipeShareSheet(
      context,
      onFriends: () {},
      onExternal: () {},
      onCopyLink: () {},
    ),
  ),
  _Shot(
    'ark_dela_lank',
    open: (context) {
      final links = _MockLinks();
      when(() => links.read(any())).thenAnswer(
        (_) async => const OwnRecipeLink(
          code: 'AbCdEfGhIjKlMnOpQrStUv',
          isOpen: true,
          isBlocked: false,
        ),
      );
      TestServiceLocator.registerMock<OwnRecipeLinkService>(links);
      TestServiceLocator.registerMock<ShareService>(_MockShare());
      return showRecipeLinkSheet(
        context,
        recipe: RecipeFactory.build(id: 'r1', title: 'Mormors köttbullar'),
        canHaveLink: true,
        isGuest: false,
        onFriends: () {},
        onText: () {},
        onTodayExternal: () {},
        onTodayCopy: () {},
      );
    },
  ),
  _Shot('ark_vanligen_fri', open: UsuallyFreeSheet.show),
  _Shot(
    'ark_receptlank',
    open: (context) {
      final appeals = _MockAppeals();
      when(() => appeals.closeReportedRecipeLink(any())).thenAnswer(
        (_) async => const ReportedRecipeLink(
          title: 'Mormors köttbullar',
          open: true,
          closed: false,
        ),
      );
      TestServiceLocator.registerMock<ModerationAppealsService>(appeals);
      return showModeratorLinkCloseSheet(context);
    },
    reach: (tester) async {
      await tester.enterText(
        find.byType(TextField),
        'butlery.se/r/Ab3dEf7h',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('link-look-up')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upphovsrättsintrång'));
    },
  ),
  _Shot(
    'ark_bjudning_dag',
    open: (context) {
      final week = _MockWeekViewModel();
      const dinner = WeeklyMenuPlanEntry(
        id: 'e1',
        day: DayOfWeek.sat,
        slot: MealSlot.middag,
        recipeId: 'r1',
        recipeTitle: 'Linsgryta',
      );
      when(() => week.plan).thenReturn(
        WeeklyMenuPlan.empty(
          userId: 'u',
          date: IsoWeekUtils.weekStartOf(_now),
        ).copyWith(entries: const [dinner]),
      );
      when(() => week.entryTitle(dinner)).thenReturn('Linsgryta');
      return showPartyDaySheet(
        context,
        vm: week,
        title: 'Vilken dag är bjudningen?',
        days: const [DayOfWeek.wed, DayOfWeek.fri, DayOfWeek.sat],
      );
    },
  ),
  _Shot(
    'ark_bjudning_mat',
    open: (context) => showPartyNeedsSheet(
      context,
      dayName: 'lördag',
      chosen: const {'nötter'},
    ),
  ),
];

class _Dropdown extends StatelessWidget {
  const _Dropdown();

  @override
  Widget build(BuildContext context) => ButleryDropdown<String>(
    label: 'Enhet',
    semanticLabel: 'Enhet',
    value: 'dl',
    onChanged: (_) {},
    options: [
      for (final unit in ['st', 'g', 'kg', 'dl', 'l', 'msk'])
        ButleryDropdownOption(value: unit, label: unit),
    ],
  );
}

Future<void> _openDropdown(WidgetTester tester) => tester.tap(find.text('dl'));

void main() {
  refuseUpdateOffLinux();

  setUpAll(() async {
    registerFallbackValue(_now);
    await loadGoldenFonts();
  });

  for (final shot in _shots) {
    for (final mode in [Brightness.light, Brightness.dark]) {
      final modeName = mode == Brightness.dark ? 'dark' : 'light';
      testWidgets(
        '${shot.name} ($modeName)',
        (tester) => withClock(Clock.fixed(_now), () async {
          setStateSurface(tester);
          final environment = await StateEnvironment.setUp(online: true);
          addTearDown(environment.tearDown);
          final plans = _MockPlanService();
          when(() => plans.readWeek(any())).thenAnswer(
            (i) async => WeeklyMenuPlanRead(
              plan: WeeklyMenuPlan.empty(
                userId: 'u',
                date: IsoWeekUtils.weekStartOf(
                  i.positionalArguments.single as DateTime,
                ),
              ),
              readFailed: false,
            ),
          );
          TestServiceLocator.registerMock<WeeklyMenuPlanService>(plans);

          late BuildContext page;
          await tester.pumpWidget(
            stateApp(
              mode: mode,
              home: Scaffold(
                backgroundColor: themeFor(mode).colorScheme.surface,
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(AppDimensions.space16),
                    child: Builder(
                      builder: (context) {
                        page = context;
                        return shot.page ??
                            Align(
                              alignment: Alignment.topLeft,
                              child: Text(
                                'Mina recept',
                                style: AppTextStyles.titleLarge,
                              ),
                            );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
          final open = shot.open;
          if (open != null) unawaited(open(page));
          await tester.pumpAndSettle();
          await shot.reach?.call(tester);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          if (linuxGoldensCompareHere) {
            await expectScreenGolden('goldens/${shot.name}_$modeName.png');
          }
        }),
        skip: !(linuxGoldensCompareHere || goldenSmokeRun),
      );
    }
  }
}
