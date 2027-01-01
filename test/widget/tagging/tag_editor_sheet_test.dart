// "Hantera taggar" (BUT-2483): tags, allergens and diets corrected in one
// sheet. Taking away a warning asks first (BUT-2550), a diet called "Passar"
// asks on its own, and only allergen choices reach the correction log.

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_decision.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/tag_overrides_log_repository.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/tag_editing_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';
import 'package:butlery/widgets/tagging/tag_editor_sheet.dart';
import 'package:butlery/widgets/tagging/tag_editor_status_card.dart';

import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/correction_reader.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

const _twoRemoved =
    'Om du tar bort dem tas receptet med i menyer för den som undviker '
    'mjölk och selleri.';

class _MockProfile extends Mock implements OwnProfileReader {}

Recipe _recipe({
  Map<String, TriState> allergens = const {},
  Map<String, TriState> diets = const {},
  Set<String> tags = const {'kyckling'},
  TagOverrides? overrides,
}) => RecipeFactory.build(id: 'r1', title: 'Kycklinggryta').copyWith(
  tagResult: TagResult(
    tags: tags,
    allergenStatus: allergens,
    dietaryStatus: diets,
    coverage: 1,
    generatedAt: DateTime(2026),
    generatorVersion: kTagGeneratorVersion,
    decisions: const [
      TagDecision(
        type: 'allergen',
        key: 'selleri',
        result: TriState.contains,
        reason: 'ingrediens',
        triggeringIngredients: ['hönsbuljongtärning'],
      ),
    ],
  ),
  tagOverrides: overrides,
);

void main() {
  late FakeFirebaseFirestore store;

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    readRecipesAs(kViewerId);
    store = FakeFirebaseFirestore();
    final log = TagOverridesLogRepository(firestore: store);
    final profile = _MockProfile();
    when(() => profile.currentUserProfile).thenReturn(
      UserProfile(
        uid: kViewerId,
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2024),
        lastActiveAt: DateTime(2024),
        allergenPreferences: const UserAllergenPreferences(
          trackedAllergens: {'mjölk'},
          trackedDietary: {'vegansk'},
        ),
      ),
    );
    final container = DIContainer();
    container.container
      ..registerSingleton<TagEditingService>(
        TagEditingService(overridesLog: () => log),
      )
      ..registerSingleton<PermissionService>(
        MockFactory.createPermissionService(currentUserId: kViewerId),
      )
      ..registerSingleton<OwnProfileReader>(profile);
    ServiceLocator.initialize(container);
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<List<Map<String, dynamic>>> logged(WidgetTester tester) async {
    // The log write is fire-and-forget, so let it land on real time.
    final docs = await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final snapshot = await store
          .collection(TagOverridesLogRepository.collectionName)
          .get();
      return [for (final d in snapshot.docs) d.data()];
    });
    return docs!;
  }

  Future<void> open(
    WidgetTester tester,
    Recipe recipe,
    void Function(TagEditorResult?) onResult, {
    Size size = const Size(400, 1400),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                onResult(await TagEditorSheet.show(context, recipe)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder row(ChoiceKeyKind kind, String key) =>
      find.byKey(TagEditorStatusCard.rowKey(kind, key));
  Finder inRow(ChoiceKeyKind kind, String key, Finder what) =>
      find.descendant(of: row(kind, key), matching: what);

  Future<void> tapVisible(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> unfold(
    WidgetTester tester,
    ChoiceKeyKind kind,
    String key,
  ) => tapVisible(tester, inRow(kind, key, find.byType(ButleryDisclosureRow)));

  Future<void> choose(
    WidgetTester tester,
    ChoiceKeyKind kind,
    String key,
    String label,
  ) async {
    await unfold(tester, kind, key);
    // The row's own value can say the same words above the choices.
    await tapVisible(tester, inRow(kind, key, find.text(label)).last);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Spara'));
    await tester.pumpAndSettle();
  }

  const allergen = ChoiceKeyKind.allergen;
  const diet = ChoiceKeyKind.diet;

  testWidgets('each row says what applies and unfolds the three choices, one '
      'row at a time', (tester) async {
    await open(
      tester,
      _recipe(
        allergens: const {
          'gluten': TriState.contains,
          'mjölk': TriState.unknown,
        },
        diets: const {'vegansk': TriState.contains},
      ),
      (_) {},
    );

    expect(inRow(allergen, 'gluten', find.text('Gluten')), findsOneWidget);
    expect(inRow(allergen, 'gluten', find.text('Innehåller')), findsOneWidget);
    expect(
      inRow(allergen, 'mjölk', find.text('Ej kontrollerat')),
      findsOneWidget,
    );
    expect(inRow(diet, 'vegansk', find.text('Vegansk')), findsOneWidget);
    expect(inRow(diet, 'vegansk', find.text('Passar inte')), findsOneWidget);
    expect(find.text('Appen avgör'), findsNothing);

    await unfold(tester, allergen, 'gluten');
    expect(
      inRow(allergen, 'gluten', find.text('Appen avgör')),
      findsOneWidget,
    );
    expect(
      inRow(allergen, 'gluten', find.text('Innehåller inte')),
      findsOneWidget,
    );

    await unfold(tester, diet, 'vegansk');
    expect(find.text('Appen avgör'), findsOneWidget);
    expect(inRow(diet, 'vegansk', find.text('Passar')), findsOneWidget);
  });

  testWidgets('taking away two found allergens asks once, naming both and '
      'where the app found them', (tester) async {
    var returned = false;
    await open(
      tester,
      _recipe(
        allergens: const {
          'selleri': TriState.contains,
          'mjölk': TriState.contains,
        },
      ),
      (_) => returned = true,
    );

    await choose(tester, allergen, 'selleri', 'Innehåller inte');
    await choose(tester, allergen, 'mjölk', 'Innehåller inte');
    expect(
      find.text('Ändrat av dig. Appen: innehåller'),
      findsNWidgets(2),
    );
    await save(tester);

    expect(find.text('Ta bort mjölk och selleri?'), findsOneWidget);
    for (final sentence in [
      'Appen hittade selleri i ”hönsbuljongtärning”.',
      'Appen hittade mjölk i receptet.',
      _twoRemoved,
    ]) {
      expect(find.textContaining(sentence), findsOneWidget, reason: sentence);
    }
    expect(returned, isFalse);
  });

  testWidgets('Avbryt in the question keeps the sheet open and saves and logs '
      'nothing', (tester) async {
    var returned = false;
    await open(
      tester,
      _recipe(allergens: const {'selleri': TriState.contains}),
      (_) => returned = true,
    );

    await choose(tester, allergen, 'selleri', 'Innehåller inte');
    await save(tester);
    // The question sits on top of the sheet, so its Avbryt is the last.
    await tester.tap(find.text('Avbryt').last);
    await tester.pumpAndSettle();

    expect(returned, isFalse);
    expect(find.text('Hantera taggar'), findsOneWidget);
    expect(await logged(tester), isEmpty);
  });

  testWidgets(
    'Ta bort saves the choice as the person\'s own and logs it once',
    (
      tester,
    ) async {
      TagEditorResult? result;
      await open(
        tester,
        _recipe(allergens: const {'selleri': TriState.contains}),
        (r) => result = r,
      );

      await choose(tester, allergen, 'selleri', 'Innehåller inte');
      await save(tester);
      await tester.tap(find.text('Ta bort'));
      await tester.pumpAndSettle();

      expect(result!.overrides.allergenOverrides, {'selleri': TriState.free});
      expect(result!.overrides.allergenEditedAt.keys, ['selleri']);
      final rows = await logged(tester);
      expect(rows, hasLength(1));
      expect(rows.single['userId'], kViewerId);
      expect(rows.single['tag'], 'selleri');
      expect(rows.single['direction'], 'contains->free');
    },
  );

  testWidgets('adding an allergen never asks and is logged', (tester) async {
    TagEditorResult? result;
    await open(
      tester,
      _recipe(allergens: const {'mjölk': TriState.free}),
      (r) => result = r,
    );

    await choose(tester, allergen, 'mjölk', 'Innehåller');
    await save(tester);

    expect(result!.overrides.allergenOverrides, {'mjölk': TriState.contains});
    expect((await logged(tester)).single['direction'], 'free->contains');
  });

  testWidgets('a warning the person set themselves is asked about too', (
    tester,
  ) async {
    TagEditorResult? result;
    await open(
      tester,
      _recipe(
        allergens: const {'mjölk': TriState.unknown},
        overrides: const TagOverrides(
          allergenOverrides: {'mjölk': TriState.contains},
        ),
      ).correctedBy(),
      (r) => result = r,
    );

    await choose(tester, allergen, 'mjölk', 'Appen avgör');
    await save(tester);
    expect(
      find.textContaining('Receptet är märkt med att det innehåller mjölk.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    expect(result!.overrides.allergenOverrides, isEmpty);
  });

  testWidgets('an unchecked allergen is called Innehåller inte only after a '
      'yes, and the question never says the app found it', (tester) async {
    TagEditorResult? result;
    await open(
      tester,
      _recipe(allergens: const {'mjölk': TriState.unknown}),
      (r) => result = r,
    );

    await choose(tester, allergen, 'mjölk', 'Innehåller inte');
    await save(tester);
    expect(find.text('Ändra till ”Innehåller inte mjölk”?'), findsOneWidget);
    expect(
      find.text(
        'Det är inte kontrollerat om receptet innehåller mjölk. Om du ändrar '
        'tas receptet med i menyer för den som undviker mjölk.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Appen hittade'), findsNothing);
    await tester.tap(find.text('Avbryt').last);
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(await logged(tester), isEmpty);

    await save(tester);
    await tester.tap(find.text('Ändra'));
    await tester.pumpAndSettle();
    expect(result!.overrides.allergenOverrides, {'mjölk': TriState.free});
    expect((await logged(tester)).single['direction'], 'unknown->free');
  });

  testWidgets('a found and an unchecked allergen are asked about one by one', (
    tester,
  ) async {
    TagEditorResult? result;
    await open(
      tester,
      _recipe(
        allergens: const {
          'selleri': TriState.contains,
          'mjölk': TriState.unknown,
        },
      ),
      (r) => result = r,
    );

    await choose(tester, allergen, 'selleri', 'Innehåller inte');
    await choose(tester, allergen, 'mjölk', 'Innehåller inte');
    await save(tester);
    expect(find.text('Ta bort selleri?'), findsOneWidget);
    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Ändra till ”Innehåller inte mjölk”?'), findsOneWidget);
    await tester.tap(find.text('Ändra'));
    await tester.pumpAndSettle();
    expect(result!.overrides.allergenOverrides, {
      'selleri': TriState.free,
      'mjölk': TriState.free,
    });
  });

  for (final (name, kind, key, pick, question) in [
    (
      'unchecked allergen',
      allergen,
      'mjölk',
      'Innehåller inte',
      'Ändra till ”Innehåller inte mjölk”?',
    ),
    ('diet', diet, 'vegansk', 'Passar', 'Ändra till vegansk?'),
  ]) {
    testWidgets('a no to the $name question after a yes to the removal saves '
        'and logs neither', (tester) async {
      var returned = false;
      await open(
        tester,
        _recipe(
          allergens: const {
            'selleri': TriState.contains,
            'mjölk': TriState.unknown,
          },
          diets: const {'vegansk': TriState.contains},
        ),
        (_) => returned = true,
      );

      await choose(tester, allergen, 'selleri', 'Innehåller inte');
      await choose(tester, kind, key, pick);
      await save(tester);
      await tester.tap(find.text('Ta bort'));
      await tester.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      await tester.tap(find.text('Avbryt').last);
      await tester.pumpAndSettle();

      expect(returned, isFalse);
      expect(find.text('Hantera taggar'), findsOneWidget);
      expect(await logged(tester), isEmpty);
    });
  }

  for (final (app, reason) in [
    (TriState.contains, 'Appen säger att receptet inte passar.'),
    (TriState.unknown, 'Appen har inte kunnat kontrollera det.'),
  ]) {
    testWidgets('a diet the app reads as ${app.name} is called Passar only '
        'after a yes of its own, and is not logged', (tester) async {
      TagEditorResult? result;
      await open(
        tester,
        _recipe(diets: {'vegansk': app}),
        (r) => result = r,
      );

      await choose(tester, diet, 'vegansk', 'Passar');
      await save(tester);
      expect(find.text('Ändra till vegansk?'), findsOneWidget);
      expect(find.textContaining(reason), findsOneWidget);
      expect(result, isNull);

      await tester.tap(find.text('Ändra'));
      await tester.pumpAndSettle();
      expect(result!.overrides.dietaryOverrides, {'vegansk': TriState.free});
      expect(await logged(tester), isEmpty);
    });
  }

  testWidgets('a "free from" that came with the recipe is shown as the '
      "giver's, with no choice made", (tester) async {
    await open(
      tester,
      _recipe(
        allergens: const {'gluten': TriState.contains},
        overrides: const TagOverrides(
          allergenOverrides: {'gluten': TriState.free},
        ),
      ).copyWith(createdBy: kViewerId),
      (_) {},
    );

    expect(
      find.text(
        'Den du fick receptet av har svarat: innehåller inte. '
        'Appen: innehåller',
      ),
      findsOneWidget,
    );
    expect(inRow(allergen, 'gluten', find.text('Innehåller')), findsOneWidget);
    await unfold(tester, allergen, 'gluten');
    final group = tester.widget<RadioGroup<dynamic>>(
      find.byWidgetPredicate((w) => w is RadioGroup),
    );
    expect(group.groupValue, isNull);
  });

  group('meal type (BUT-2793)', () {
    testWidgets('lists every MealTypes.all choice and saves the selected one', (
      tester,
    ) async {
      TagEditorResult? result;
      await open(tester, _recipe(), (r) => result = r);

      expect(find.text('MÅLTIDSTYP'), findsOneWidget);
      for (final type in MealTypes.all) {
        expect(
          find.byKey(ValueKey('tag-editor-meal-type-$type')),
          findsOneWidget,
          reason: type,
        );
      }

      await tapVisible(
        tester,
        find.byKey(const ValueKey('tag-editor-meal-type-Grundrecept')),
      );
      await save(tester);

      expect(result!.mealType, MealTypes.grundrecept);
    });
  });

  group('tags', () {
    testWidgets('one is taken away, put back and a new one written', (
      tester,
    ) async {
      TagEditorResult? result;
      await open(
        tester,
        _recipe(tags: const {'kyckling', 'medel'}),
        (r) => result = r,
      );

      await tester.tap(find.byTooltip('Ta bort Kyckling'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('tag-editor-tag-kyckling')),
        findsNothing,
      );
      final removed = find.byKey(const ValueKey('tag-editor-removed-kyckling'));
      expect(removed, findsOneWidget);

      await tapVisible(tester, removed);
      expect(removed, findsNothing);
      expect(
        find.byKey(const ValueKey('tag-editor-tag-kyckling')),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextFormField), 'Ugnsrätt');
      await tester.tap(find.byTooltip('Lägg till tagg'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(result!.overrides.addedTags, {'ugnsrätt'});
      expect(result!.overrides.removedTags, isEmpty);
    });

    testWidgets('an empty tag and one the recipe has are refused at the '
        'field', (tester) async {
      await open(tester, _recipe(), (_) {});

      await tester.tap(find.byTooltip('Lägg till tagg'));
      await tester.pumpAndSettle();
      expect(find.text('Ange en tagg'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'kyckling');
      await tester.tap(find.byTooltip('Lägg till tagg'));
      await tester.pumpAndSettle();
      expect(find.text('Taggen finns redan'), findsOneWidget);
    });
  });

  testWidgets('Avbryt closes the sheet without a result, even after an edit', (
    tester,
  ) async {
    TagEditorResult? result = const TagEditorResult(
      overrides: TagOverrides(addedTags: {'sentinel'}),
      mealType: 'Middag',
    );
    await open(tester, _recipe(), (r) => result = r);
    await tester.tap(find.byTooltip('Ta bort Kyckling'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();

    expect(find.byType(TagEditorSheet), findsNothing);
    expect(result, isNull);
  });

  testWidgets('at double text size on a small phone nothing overflows and '
      'Spara stays in reach', (tester) async {
    await open(
      tester,
      _recipe(
        allergens: const {'gluten': TriState.contains},
        diets: const {'vegansk': TriState.contains},
      ),
      (_) {},
      size: const Size(320, 700),
      textScale: 2,
    );
    await unfold(tester, allergen, 'gluten');

    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Spara')).bottom, lessThan(700));
  });

  testWidgets('tags stand first, then meal type, then allergens and diets, '
      'and the meal chips start where the card text does', (tester) async {
    await open(
      tester,
      _recipe(allergens: const {'mjölk': TriState.contains}),
      (_) {},
    );

    double top(Finder what) => tester.getTopLeft(what).dy;
    final tag = find.byKey(const ValueKey('tag-editor-tag-kyckling'));
    final chip = find.byKey(
      ValueKey('tag-editor-meal-type-${MealTypes.all.first}'),
    );
    expect(top(tag), lessThan(top(chip)));
    expect(top(chip), lessThan(top(row(allergen, 'mjölk'))));
    expect(
      tester.getTopLeft(chip).dx,
      tester.getTopLeft(inRow(allergen, 'mjölk', find.text('Mjölk'))).dx,
    );
  });
}
