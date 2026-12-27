/// BUT-2660: the recipes the user is invited to, beside their own. With the
/// gate off nothing listens and the library is the user's own list itself.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/modules/invited_recipe_module.dart';

import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../test_support/invited_recipes.dart';

class _Tagging extends Mock implements TaggingService {}

void main() {
  setUpAll(() => registerFallbackValue(RecipeFactory.build()));

  late FakeInvitedRecipes copies;
  late _Tagging tagging;
  late InvitedRecipeModule module;
  late bool on;
  late int changes;

  setUp(() {
    copies = FakeInvitedRecipes();
    tagging = _Tagging();
    on = true;
    changes = 0;
    module = InvitedRecipeModule(
      gate: invitationsGate(() => on),
      repository: () => copies,
      tagging: () => tagging,
      onChanged: () => changes++,
    );
  });

  tearDown(() => module.stop());

  List<Recipe> own(List<String> ids) => List.unmodifiable([
    for (final id in ids) RecipeFactory.build(id: id, title: 'egen $id'),
  ]);

  Recipe fresh(String id) =>
      invitedRecipe(id, allergens: const {'gluten': TriState.free});

  List<String> library(List<Recipe> mine) => [
    for (final r in module.libraryOver(mine)) r.id,
  ];

  TagResult counted({
    TriState gluten = TriState.free,
    String version = kTagGeneratorVersion,
  }) => TagResult(
    tags: const {},
    allergenStatus: {'gluten': gluten},
    dietaryStatus: const {},
    coverage: 1,
    generatedAt: DateTime(2026, 12),
    generatorVersion: version,
  );

  TriState gluten(String id) =>
      AllergenVerdict.forAllergen(module.byId(id)!, 'gluten').effective;

  group('with the gate off', () {
    test('nothing is asked for, however often it is told to watch', () {
      on = false;
      module
        ..watch('me')
        ..watch('me')
        ..watch('someone-else');

      expect(copies.asked, 0);
    });

    test('the library is the very list handed in', () {
      on = false;
      module.watch('me');
      final mine = own(['a']);

      expect(module.libraryOver(mine), same(mine));
      expect(module.byId('r1'), isNull);
    });

    test('switched off later, what was read is no longer answered', () {
      module.watch('me');
      copies.deliver([fresh('r1')]);
      expect(library(own(['a'])), ['a', 'r1']);

      on = false;
      final mine = own(['a']);
      expect(module.libraryOver(mine), same(mine));
      expect(module.byId('r1'), isNull);
    });
  });

  group('watching', () {
    test('starts once and follows the copies', () {
      module
        ..watch('me')
        ..watch('me');
      expect(copies.asked, 1);
      expect(copies.listening, 1);

      copies.deliver([fresh('r1')]);
      expect(library(own(['a'])), ['a', 'r1']);
      expect(changes, 1);

      copies.deliver(const []);
      expect(library(own(['a'])), ['a']);
      expect(changes, 2);
    });

    test('another user gets none of the first one\'s', () {
      module.watch('me');
      copies.deliver([fresh('r1')]);

      module.watch('you');
      expect(copies.asked, 2);
      expect(copies.listening, 1);
      expect(library(own([])), isEmpty);
      expect(module.byId('r1'), isNull);
    });

    test('stop ends it and forgets', () {
      module.watch('me');
      copies.deliver([fresh('r1')]);
      module.stop();

      expect(copies.listening, 0);
      expect(library(own([])), isEmpty);
    });

    test('an error keeps what was read, and the next watch starts again', () {
      module.watch('me');
      copies
        ..deliver([fresh('r1')])
        ..fail(StateError('offline'));

      expect(copies.listening, 0);
      expect(library(own([])), ['r1']);

      module.watch('me');
      expect(copies.asked, 2);
      copies.deliver([fresh('r2')]);
      expect(library(own([])), ['r2']);
    });
  });

  group('the library', () {
    test('has the user\'s own recipe when both have the id, once', () {
      module.watch('me');
      copies.deliver([fresh('a'), fresh('r1'), fresh('r1')]);

      final all = module.libraryOver(own(['a', 'b']));
      expect(all.map((r) => r.id), ['a', 'b', 'r1']);
      expect(all.first.invitation, isNull);
    });

    test('is the same list until something changes', () {
      module.watch('me');
      copies.deliver([fresh('r1')]);
      final mine = own(['a']);

      final first = module.libraryOver(mine);
      expect(module.libraryOver(mine), same(first));
      expect(module.libraryOver(own(['a'])), isNot(same(first)));
      copies.deliver([fresh('r1')]);
      expect(module.libraryOver(mine), isNot(same(first)));
    });
  });

  group('tags the owner\'s phone wrote with another tagger', () {
    Recipe stale({
      TriState status = TriState.free,
      List<String> ingredients = const ['2 dl mjöl'],
      bool isFavorite = false,
    }) => invitedRecipe(
      'r1',
      allergens: {'gluten': status},
      version: '1.0.0',
      ingredients: ingredients,
      isFavorite: isFavorite,
    );

    test('prove nothing free until they are counted here', () async {
      final answer = Completer<TagResult?>();
      when(() => tagging.generateTags(any())).thenAnswer((_) => answer.future);
      module.watch('me');
      copies.deliver([stale()]);

      expect(gluten('r1'), TriState.unknown);

      answer.complete(counted());
      await pumpEventQueue();
      expect(gluten('r1'), TriState.free);
      expect(changes, 2);
    });

    test('still say what the recipe contains meanwhile, and when the count '
        'finds nothing out', () async {
      final answers = <Future<TagResult?> Function()>[
        () async => null,
        () async => counted(version: 'failed'),
        () async => counted(version: 'lookup_timeout'),
        () async => throw StateError('no registry'),
      ];
      for (final answer in answers) {
        when(() => tagging.generateTags(any())).thenAnswer((_) => answer());
        module
          ..stop()
          ..watch('me');
        copies.deliver([stale(status: TriState.contains)]);
        expect(gluten('r1'), TriState.contains);
        await pumpEventQueue();
        expect(gluten('r1'), TriState.contains);
      }
    });

    test('are counted once while the food is the same', () async {
      when(
        () => tagging.generateTags(any()),
      ).thenAnswer((_) async => counted());
      module.watch('me');
      copies.deliver([stale()]);
      await pumpEventQueue();

      copies.deliver([stale(isFavorite: true)]);
      expect(gluten('r1'), TriState.free);
      expect(module.byId('r1')!.isFavorite, isTrue);
      await pumpEventQueue();
      verify(() => tagging.generateTags(any())).called(1);

      copies.deliver([
        stale(ingredients: const ['2 dl vetemjöl']),
      ]);
      expect(gluten('r1'), TriState.unknown);
      await pumpEventQueue();
      verify(() => tagging.generateTags(any())).called(1);
    });

    test('an answer for the food as it was is not laid on the new', () async {
      final old = Completer<TagResult?>();
      final now = Completer<TagResult?>();
      when(() => tagging.generateTags(any())).thenAnswer(
        (call) =>
            (call.positionalArguments.single as Recipe).ingredients.single ==
                '2 dl mjöl'
            ? old.future
            : now.future,
      );
      module.watch('me');
      copies
        ..deliver([stale()])
        ..deliver([
          stale(ingredients: const ['2 dl vetemjöl']),
        ]);

      old.complete(counted());
      await pumpEventQueue();
      expect(gluten('r1'), TriState.unknown);

      now.complete(counted(gluten: TriState.contains));
      await pumpEventQueue();
      expect(gluten('r1'), TriState.contains);
    });

    test('an answer after the sign-out brings nothing back', () async {
      final answer = Completer<TagResult?>();
      when(() => tagging.generateTags(any())).thenAnswer((_) => answer.future);
      module.watch('me');
      copies.deliver([stale()]);
      module.stop();
      answer.complete(counted());
      await pumpEventQueue();

      expect(module.byId('r1'), isNull);
      expect(changes, 1);
    });

    test('are left alone when a newer app has marked them', () async {
      module.watch('me');
      copies.deliver([
        invitedRecipe(
          'r1',
          allergens: const {'gluten': TriState.contains},
          version: 'stale-properties@99.0.0',
        ),
      ]);
      await pumpEventQueue();

      verifyNever(() => tagging.generateTags(any()));
      expect(gluten('r1'), TriState.contains);
    });

    test('are left alone when they are from this tagger', () async {
      module.watch('me');
      copies.deliver([fresh('r1')]);
      await pumpEventQueue();

      verifyNever(() => tagging.generateTags(any()));
      expect(gluten('r1'), TriState.free);
    });
  });
}
