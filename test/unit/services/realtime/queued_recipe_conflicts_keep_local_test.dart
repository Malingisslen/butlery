/// BUT-2654: "Behåll min version" writes the device's content, but who the
/// recipe is shared with, and the revision it builds on, are the server's.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/realtime/conflict_resolution_module.dart';
import 'package:butlery/services/realtime/queued_recipe_conflicts.dart';
import 'package:butlery/services/realtime/realtime_types.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

class _MockConflicts extends Mock implements ConflictResolutionModule {}

Future<Recipe> _keepLocal(Recipe local, Recipe remote) async {
  late Recipe written;
  await QueuedRecipeConflicts(
    conflicts: _MockConflicts(),
    currentUserId: () => 'me',
    writeOwnRecipe: (recipe) async => written = recipe,
  ).keepLocal(
    ConflictEvent(
      collectionPath: 'recipes',
      docId: 'r1',
      localValue: QueuedRecipeConflicts.asResource(local, 'me'),
      remoteValue: QueuedRecipeConflicts.asResource(remote, 'me'),
      chosenStrategy: ConflictResolutionStrategy.localWon,
      entity: ConflictEntity.recipeOwn,
      occurredAt: DateTime(2026, 10, 8),
      origin: ConflictOrigin.queue,
    ),
  );
  return written;
}

Recipe _version(String title, RecipeType type, {double? rating}) => Recipe(
  core: RecipeFactory.build(
    id: 'r1',
    title: title,
  ).core.copyWith(rating: rating),
  type: type,
  rev: 5,
);

void main() {
  group('sharing was changed on another device meanwhile', () {
    test('turned off: the rating it put back stays', () async {
      final written = await _keepLocal(
        _version('Min', RecipeType.collaborative),
        _version('Serverns', RecipeType.personal, rating: 4),
      );

      expect(written.title, 'Min');
      expect(written.core.rating, 4);
    });

    test('turned on: the private rating is not written for members', () async {
      final written = await _keepLocal(
        _version('Min', RecipeType.personal, rating: 4),
        _version('Serverns', RecipeType.collaborative),
      );

      expect(written.title, 'Min');
      expect(written.core.rating, isNull);
    });

    test('a removed photo and the page text go with the version', () async {
      final mine = _version('Min', RecipeType.personal);
      final written = await _keepLocal(
        Recipe(
          core: mine.core.copyWith(
            sourceText: 'Sidans text',
            removedPhotoUrls: const ['https://x/foto.jpg'],
          ),
          type: mine.type,
        ),
        _version('Serverns', RecipeType.collaborative),
      );

      expect(written.core.sourceText, 'Sidans text');
      expect(written.core.removedPhotoUrls, ['https://x/foto.jpg']);
    });

    test('turned on with nothing moved: the rating stays', () async {
      final written = await _keepLocal(
        _version('Min', RecipeType.personal, rating: 4),
        _version('Serverns', RecipeType.collaborative, rating: 3),
      );

      expect(written.core.rating, 3);
    });
  });

  test('keepLocal writes the local core with the server\'s sharing', () async {
    final local = Recipe(
      core: RecipeFactory.build(id: 'r1', title: 'Min').core,
      type: RecipeType.collaborative,
      rev: 2,
    );
    final remote = Recipe(
      core: RecipeFactory.build(id: 'r1', title: 'Serverns').core,
      type: RecipeType.collaborative,
      socialData: RecipeSocialData(
        ownerId: 'me',
        memberPermissions: const {'friend': ResourcePermission.editor},
      ),
      rev: 5,
    );
    final written = await _keepLocal(local, remote);

    expect(written.core, same(local.core));
    expect(written.type, RecipeType.collaborative);
    expect(written.socialData, same(remote.socialData));
    expect(written.rev, 5);
  });
}
