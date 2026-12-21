/// The "Vad vill du ändra?" field on a real week menu view model over a
/// mocked service: what the week_edit widget tests share.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_edit_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_composer.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../household_week_harness.dart';

class _FakeVoice extends Fake implements VoiceCaptureService {}

/// A recipe whose id and title are [id], so a plan entry names it by title.
Recipe weRecipe(
  String id, {
  Set<String> tags = const {},
  Map<String, TriState> allergens = const {},
}) => RecipeFactory.build(id: id, title: id, mealType: 'Middag').copyWith(
  tagResult: TagResult(
    tags: tags,
    allergenStatus: allergens,
    dietaryStatus: const {},
    coverage: 1.0,
    generatedAt: DateTime(2026),
    generatorVersion: kTagGeneratorVersion,
  ),
);

WeeklyMenuPlanEntry weDish(
  DayOfWeek day,
  String recipeId, {
  MealSlot slot = MealSlot.middag,
}) => WeeklyMenuPlanEntry(
  id: 'e-${day.name}',
  day: day,
  slot: slot,
  recipeId: recipeId,
  recipeTitle: recipeId,
);

const weAvoidsMilk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

/// The mocktail fallbacks the week edit stubs need; call from `setUpAll`.
void weRegisterFallbacks() {
  registerFallbackValue(hhWeek(const []));
  registerFallbackValue(weDish(DayOfWeek.mon, 'x'));
  registerFallbackValue(DayOfWeek.mon);
  registerFallbackValue(MealSlot.middag);
  registerFallbackValue(<BoxSlot, Lunchbox>{});
  registerFallbackValue(DateTime(2026));
}

/// Registers the voice service the mic button resolves; call from `setUp`.
Future<void> weSetUpVoice() async {
  await GetIt.instance.reset();
  prod_di.ServiceLocator.reset();
  GetIt.instance.registerSingleton<VoiceCaptureService>(_FakeVoice());
  prod_di.ServiceLocator.initialize(DIContainer());
}

Future<void> weTearDownVoice() async {
  await GetIt.instance.reset();
  prod_di.ServiceLocator.reset();
}

class WeekEditRig {
  WeekEditRig({
    required this.service,
    required this.shopping,
    required this.week,
    required this.household,
    required this.fields,
  });

  final HouseholdWeekService service;
  final MockShopping shopping;
  final WeeklyMenuPlanViewModel week;
  final HouseholdWeekViewModel household;

  /// The field view models the composer made.
  final List<WeekEditViewModel> fields;

  WeekEditViewModel get field => fields.last;

  /// Another member's save of [plan] reaches this screen.
  Future<void> otherSaves(WidgetTester tester, WeeklyMenuPlan plan) async {
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    service.writes.add(plan.id);
    await tester.pumpAndSettle();
  }
}

/// The composer over [plan] as the week menu mounts it. Call inside
/// `withClock(Clock.fixed(hhNow), ...)`.
Future<WeekEditRig> pumpWeekEdit(
  WidgetTester tester,
  WeeklyMenuPlan plan, {
  List<Recipe> library = const [],
  MealAllergenScope? scope,
  bool asList = false,
  bool liveMenu = false,
  bool hidden = false,
  VoidCallback? onReplan,
  bool adult = true,
  bool onShoppingList = false,
  double textScale = 1,
  Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor,
  Future<Lexicon?> Function()? loadLexicon,
}) async {
  SharedPreferences.setMockInitialValues({});
  final service = HouseholdWeekService();
  addTearDown(service.writes.close);
  stubWeekEdits(service);
  when(() => service.overflowTrayOwnerId).thenReturn(null);
  when(() => service.readWeek(any())).thenAnswer(
    (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
  );
  final recipes = MockRecipes();
  when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
  when(() => recipes.recipes).thenReturn(library);
  when(() => recipes.getRecipeById(any())).thenAnswer((i) {
    final id = i.positionalArguments.first as String;
    return library.where((r) => r.id == id).firstOrNull;
  });
  final shopping = MockShopping();
  when(() => shopping.weekHasList(any())).thenReturn(onShoppingList);
  final week = WeeklyMenuPlanViewModel(
    service: service,
    recipeService: recipes,
    shoppingListGenerator: shopping,
  );
  addTearDown(week.dispose);
  await week.loadWeek(hhNow);
  final household = HouseholdWeekViewModel(
    loadRoster: () async => hhRoster,
    currentUserId: () => 'me',
    isAdult: () => adult,
    seen: SeenChangesStore(writeDelay: Duration.zero),
  );
  addTearDown(household.dispose);
  await household.show(week.plan);
  final fields = <WeekEditViewModel>[];
  final wishText = TextEditingController();
  addTearDown(wishText.dispose);
  tester.view.physicalSize = const Size(360 * 3, 900 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: MultiProvider(
        providers: [
          ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(value: week),
          ChangeNotifierProvider<HouseholdWeekViewModel?>.value(
            value: household,
          ),
        ],
        child: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                // Stands in for the wish field in the week's top.
                TextField(controller: wishText),
                WeekEditComposer(
                  controller: wishText,
                  onReplan: onReplan,
                  asList: asList,
                  liveMenu: liveMenu,
                  hidden: hidden,
                  findingsFor: findingsFor,
                  createField: (w) {
                    final field = WeekEditViewModel(
                      week: w,
                      loadLexicon:
                          loadLexicon ??
                          () => const CodeLexiconProvider().load(),
                      recipes: () => library,
                      scope: () => scope,
                    );
                    fields.add(field);
                    return field;
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return WeekEditRig(
    service: service,
    shopping: shopping,
    week: week,
    household: household,
    fields: fields,
  );
}

/// Types [text] in the wish field and asks for it to be read as a change, as
/// the opened box's main button does on a full week.
Future<void> weSend(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
  final composer = tester.state<WeekEditComposerState>(
    find.byType(WeekEditComposer),
  );
  await tester.runAsync(
    () => composer.readChange(text, keepWhenNotUnderstood: true),
  );
  await tester.pumpAndSettle();
}
