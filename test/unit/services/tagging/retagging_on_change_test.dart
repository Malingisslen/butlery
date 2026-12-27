library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/retagging_scheduler.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

class _Tagging extends Mock implements TaggingService {}

final _before = DateTime.utc(2026, 12, 1);
final _after = DateTime.utc(2026, 12, 20);

void main() {
  late _Tagging tagging;
  late List<Recipe> recipes;
  late List<Recipe> saved;
  late DateTime readAt;
  late void Function() changed;
  late int tried;

  setUpAll(() {
    registerFallbackValue(RecipeBuilder().build());
    registerFallbackValue(DateTime(2026));
  });

  TagResult milk(
    TriState status, {
    String version = kTagGeneratorVersion,
    TriState? vegan,
    bool isPartial = false,
  }) => TagResult(
    tags: const {'pasta'},
    allergenStatus: {'mjölk': status},
    dietaryStatus: {'vegan': ?vegan},
    coverage: 1,
    unknownIngredients: const [],
    generatedAt: DateTime.utc(2026, 12, 2),
    generatorVersion: version,
    ingredientsAt: _before,
    isPartial: isPartial,
  );

  Recipe stored(TagResult result) => RecipeBuilder()
      .withId('r1')
      .withIngredients(['tomat'])
      .withTagResult(result)
      .build();

  Future<TagResult?> found(TagResult result) async {
    tried++;
    return result.copyWith(ingredientsAt: readAt);
  }

  void finds(TagResult result) => when(
    () => tagging.readTags(any()),
  ).thenAnswer((_) => found(result));

  RetaggingScheduler scheduler() {
    final made = RetaggingScheduler(
      taggingService: tagging,
      getRecipes: () async => recipes,
      saveRecipe: (recipe) async => saved.add(recipe),
    );
    addTearDown(made.dispose);
    return made;
  }

  setUp(() {
    tagging = _Tagging();
    recipes = [stored(milk(TriState.free))];
    saved = [];
    readAt = _before;
    tried = 0;
    when(() => tagging.ingredientsReadAt()).thenAnswer((_) async => readAt);
    when(() => tagging.addIngredientsListener(any())).thenAnswer(
      (call) => changed = call.positionalArguments.first as void Function(),
    );
  });

  test('a change after the start is tried five seconds later, unasked', () {
    fakeAsync((async) {
      finds(milk(TriState.free));
      scheduler().scheduleRetaggingCheck();
      async.elapse(const Duration(seconds: 6));
      expect(tried, 1);
      expect(saved, isEmpty);

      finds(milk(TriState.contains));
      readAt = _after;
      changed();
      async.elapse(const Duration(seconds: 4));
      expect(saved, isEmpty);
      async.elapse(const Duration(seconds: 1));

      expect(
        saved.single.core.tagResult!.allergenStatus['mjölk'],
        TriState.contains,
      );
    });
  });

  test('a change while a run is under way makes it run again', () {
    fakeAsync((async) {
      final first = Completer<TagResult?>();
      when(() => tagging.readTags(any())).thenAnswer((_) => first.future);
      scheduler().scheduleRetaggingCheck();
      async.elapse(const Duration(seconds: 6));

      // The run is still waiting for the answer from before the change.
      finds(milk(TriState.contains));
      readAt = _after;
      changed();
      first.complete(milk(TriState.free));
      async.elapse(const Duration(seconds: 6));

      expect(
        saved.single.core.tagResult!.allergenStatus['mjölk'],
        TriState.contains,
      );
    });
  });

  test('a recipe that has got its first ingredients since it was tagged is '
      'tagged', () async {
    recipes = [stored(TagResult.empty())];
    finds(milk(TriState.contains));
    when(
      () => tagging.generateTags(any()),
    ).thenAnswer((_) => found(milk(TriState.contains)));

    expect(await scheduler().triggerManualRetagging(), 1);

    expect(
      saved.single.core.tagResult!.allergenStatus['mjölk'],
      TriState.contains,
    );
  });

  test('a partial answer is not saved over a complete one', () async {
    finds(milk(TriState.unknown, isPartial: true));

    expect(await scheduler().triggerManualRetagging(), 0);

    expect(tried, 1);
    expect(saved, isEmpty);
  });

  test('an older app takes back a newer dietary free that a new run '
      'contradicts', () async {
    recipes = [
      stored(milk(TriState.contains, version: '99.0.0', vegan: TriState.free)),
    ];
    finds(milk(TriState.contains, vegan: TriState.contains));
    // Only a newer registry than it was made from can take anything back.
    readAt = _after;

    expect(await scheduler().triggerManualRetagging(), 1);

    final result = saved.single.core.tagResult!;
    expect(result.generatorVersion, 'stale-properties@99.0.0');
    expect(result.needsRetagging, isTrue);
  });
}
