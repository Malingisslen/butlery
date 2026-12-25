import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/public_recipe_repository.dart';
import 'package:butlery/services/recipe/public_recipe_service.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

class _Repo extends Fake implements PublicRecipeRepository {
  final List<String> askedFor = [];
  Future<Map<String, int>> Function(String ownerId) answer = (_) async => {};

  @override
  Future<Map<String, int>> fetchSaveCounts(String ownerId) {
    askedFor.add(ownerId);
    return answer(ownerId);
  }
}

Recipe _recipe(
  String id, {
  String createdBy = 'malin',
  bool showOnProfile = true,
}) =>
    RecipeFactory.build(id: id, createdBy: createdBy)
      ..core.showOnProfile = showOnProfile;

void main() {
  late _Repo repo;
  late PublicRecipeService service;
  String? signedIn;

  setUp(() {
    repo = _Repo();
    signedIn = 'malin';
    service = PublicRecipeService(
      repository: repo,
      currentUserId: () => signedIn,
    );
  });

  test('writes the number out, and says nothing when nobody has saved it, '
      'after one read', () async {
    repo.answer = (_) async => {'tre': 3, 'tak': 100, 'nara': 99};

    expect(
      await Future.wait([
        service.savedByLabel(_recipe('tre')),
        service.savedByLabel(_recipe('nara')),
      ]),
      ['3', '99'],
    );
    expect(await service.savedByLabel(_recipe('tak')), '99+');
    expect(await service.savedByLabel(_recipe('ingen')), isNull);
    expect(repo.askedFor, ['malin']);
  });

  test('reads nothing for a recipe that is not the user\'s own public '
      'one', () async {
    await service.savedByLabel(_recipe('privat', showOnProfile: false));
    await service.savedByLabel(_recipe('annas', createdBy: 'anna'));
    signedIn = null;
    await service.savedByLabel(_recipe('utloggad'));

    expect(repo.askedFor, isEmpty);
  });

  test('another account gets its own numbers', () async {
    repo.answer = (uid) async => {'r': uid == 'malin' ? 3 : 8};
    expect(await service.savedByLabel(_recipe('r')), '3');

    signedIn = 'anna';
    expect(await service.savedByLabel(_recipe('r', createdBy: 'anna')), '8');
    expect(repo.askedFor, ['malin', 'anna']);
  });

  test('numbers that arrive after an account switch are not shown', () async {
    final slow = Completer<Map<String, int>>();
    repo.answer = (_) => slow.future;

    final label = service.savedByLabel(_recipe('r'));
    signedIn = 'anna';
    slow.complete({'r': 3});

    expect(await label, isNull);
  });

  test('a failed read shows nothing and is tried again', () async {
    repo.answer = (_) async => throw Exception('unavailable');
    expect(await service.savedByLabel(_recipe('r')), isNull);

    repo.answer = (_) async => {'r': 2};
    expect(await service.savedByLabel(_recipe('r')), '2');
    expect(repo.askedFor, hasLength(2));
  });
}
