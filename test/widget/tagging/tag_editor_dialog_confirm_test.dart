// BUT-2550: taking away an allergen the app found in "Hantera taggar" asks
// once per save, and every saved allergen choice is written to the correction
// log through TagEditingService.

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_decision.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/tag_overrides_log_repository.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/tag_editing_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/widgets/tagging/tag_editor_dialog.dart';

import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

Recipe _recipe({
  required Map<String, TriState> allergens,
  TagOverrides? overrides,
}) => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Kycklinggryta',
    description: '',
    ingredients: const [],
    instructions: const [],
    mealType: 'Middag',
    createdBy: 'u1',
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
    tagResult: TagResult(
      tags: const {},
      allergenStatus: allergens,
      dietaryStatus: const {},
      coverage: 1.0,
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
  ),
  type: RecipeType.personal,
);

void main() {
  late FakeFirebaseFirestore store;

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    store = FakeFirebaseFirestore();
    final log = TagOverridesLogRepository(firestore: store);
    final container = DIContainer();
    container.container.registerSingleton<TagEditingService>(
      TagEditingService(overridesLog: () => log),
    );
    container.container.registerSingleton<PermissionService>(
      MockFactory.createPermissionService(currentUserId: 'u1'),
    );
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
    void Function(TagOverrides?) onResult,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                onResult(await TagEditorDialog.show(context, recipe)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String key, String label) async {
    final choice = find.descendant(
      of: find.byKey(ValueKey('allergen-choice-$key')),
      matching: find.text(label),
    );
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Spara'));
    await tester.pumpAndSettle();
  }

  testWidgets('removing two found allergens asks once, naming both and where '
      'the app found them', (tester) async {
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

    await choose(tester, 'selleri', 'Innehåller inte');
    await choose(tester, 'mjölk', 'Innehåller inte');
    await save(tester);

    expect(find.text('Ta bort mjölk och selleri?'), findsOneWidget);
    expect(
      find.textContaining('Appen hittade selleri i "hönsbuljongtärning".'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Appen hittade mjölk i receptet.'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Om du tar bort dem tas receptet med i menyer för den som undviker '
        'mjölk och selleri.',
      ),
      findsOneWidget,
    );
    expect(returned, isFalse);
  });

  testWidgets('Avbryt keeps the editor open and saves and logs nothing', (
    tester,
  ) async {
    var returned = false;
    await open(
      tester,
      _recipe(allergens: const {'selleri': TriState.contains}),
      (_) => returned = true,
    );

    await choose(tester, 'selleri', 'Innehåller inte');
    await save(tester);
    expect(find.text('Ta bort selleri?'), findsOneWidget);
    // The confirmation sits on top of the editor, so its Avbryt is the last.
    await tester.tap(find.text('Avbryt').last);
    await tester.pumpAndSettle();

    expect(returned, isFalse);
    expect(find.text('Hantera taggar'), findsOneWidget);
    expect(await logged(tester), isEmpty);
  });

  testWidgets('Ta bort saves the choice and logs it once', (tester) async {
    TagOverrides? result;
    await open(
      tester,
      _recipe(allergens: const {'selleri': TriState.contains}),
      (r) => result = r,
    );

    await choose(tester, 'selleri', 'Innehåller inte');
    await save(tester);
    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    expect(result!.allergenOverrides, {'selleri': TriState.free});
    final rows = await logged(tester);
    expect(rows, hasLength(1));
    expect(rows.single['userId'], 'u1');
    expect(rows.single['tag'], 'selleri');
    expect(rows.single['direction'], 'contains->free');
  });

  testWidgets('adding an allergen never asks and is logged', (tester) async {
    TagOverrides? result;
    await open(
      tester,
      _recipe(
        allergens: const {
          'selleri': TriState.contains,
          'mjölk': TriState.free,
        },
        overrides: const TagOverrides(
          allergenOverrides: {'mjölk': TriState.free},
        ),
      ),
      (r) => result = r,
    );

    await choose(tester, 'mjölk', 'Innehåller');
    await save(tester);

    expect(find.textContaining('Ta bort'), findsNothing);
    expect(result!.allergenOverrides, {'mjölk': TriState.contains});
    final rows = await logged(tester);
    expect(rows, hasLength(1));
    expect(rows.single['direction'], 'free->contains');
  });

  testWidgets('a removal confirmed in an earlier save does not ask again', (
    tester,
  ) async {
    TagOverrides? result;
    await open(
      tester,
      _recipe(
        allergens: const {'selleri': TriState.contains},
        overrides: const TagOverrides(
          allergenOverrides: {'selleri': TriState.free},
        ),
      ),
      (r) => result = r,
    );

    await save(tester);

    expect(find.text('Ta bort selleri?'), findsNothing);
    expect(result!.allergenOverrides, {'selleri': TriState.free});
    expect(await logged(tester), isEmpty);
  });
}
