/// BUT-681: what a tapped or pasted recipe link opens.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/recipe_link_repository.dart';
import 'package:butlery/services/recipe/linked_recipe_service.dart';

import '../../../infrastructure/factories/linked_recipe_answer.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';

class _Links extends Mock implements RecipeLinkRepository {}

Matcher _failsWith(LinkedRecipeFailure failure) => throwsA(
  isA<LinkedRecipeException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  late _Links links;
  late bool online;
  late Future<Recipe?> Function(String) readOwn;
  final shared = LinkedRecipe.fromAnswer(linkedRecipeAnswer());

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() {
    links = _Links();
    online = true;
    readOwn = (_) async => null;
    when(() => links.ownRecipeIdFor(any())).thenAnswer((_) async => null);
    when(() => links.readLinkedRecipe(any())).thenAnswer((_) async => shared);
  });

  LinkedRecipeService service() => LinkedRecipeService(
    repository: links,
    readOwnRecipe: (id) => readOwn(id),
    isOnline: () => online,
    ownLookupBudget: const Duration(milliseconds: 20),
  );

  test("someone else's link opens what the server shows", () async {
    expect(await service().open(linkedRecipeCode), same(shared));
  });

  test(
    'a link of my own opens my recipe, and the server is not asked',
    () async {
      final mine = RecipeFactory.build(id: 'my-stew', createdBy: 'me');
      when(
        () => links.ownRecipeIdFor(linkedRecipeCode),
      ).thenAnswer((_) async => 'my-stew');
      readOwn = (id) async => id == 'my-stew' ? mine : null;

      final opened = await service().open(linkedRecipeCode);

      expect(opened.isOwn, isTrue);
      expect(opened.recipe, same(mine));
      expect(opened.photoUrl, isNull);
      verifyNever(() => links.readLinkedRecipe(any()));
    },
  );

  test(
    'my own recipe that cannot be read is never offered as a copy',
    () async {
      when(
        () => links.ownRecipeIdFor(any()),
      ).thenAnswer((_) async => 'my-stew');
      readOwn = (_) async => throw StateError('x');

      await expectLater(
        service().open(linkedRecipeCode),
        _failsWith(LinkedRecipeFailure.other),
      );
      verifyNever(() => links.readLinkedRecipe(any()));
    },
  );

  test('a failed or slow look among my own links asks the server', () async {
    when(() => links.ownRecipeIdFor(any())).thenThrow(StateError('x'));
    expect(await service().open(linkedRecipeCode), same(shared));

    when(
      () => links.ownRecipeIdFor(any()),
    ).thenAnswer((_) => Completer<String?>().future);
    expect(await service().open(linkedRecipeCode), same(shared));
  });

  test('what is not a code is gone without a question', () async {
    await expectLater(
      service().open('Ab3dEf9h'),
      _failsWith(LinkedRecipeFailure.gone),
    );
    verifyZeroInteractions(links);
  });

  test('an unexplained failure with no connection is offline', () async {
    void serverFails(LinkedRecipeFailure failure) => when(
      () => links.readLinkedRecipe(any()),
    ).thenThrow(LinkedRecipeException(failure));

    serverFails(LinkedRecipeFailure.other);
    await expectLater(
      service().open(linkedRecipeCode),
      _failsWith(LinkedRecipeFailure.other),
    );

    online = false;
    await expectLater(
      service().open(linkedRecipeCode),
      _failsWith(LinkedRecipeFailure.offline),
    );

    serverFails(LinkedRecipeFailure.gone);
    await expectLater(
      service().open(linkedRecipeCode),
      _failsWith(LinkedRecipeFailure.gone),
    );
  });
}
