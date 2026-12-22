import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_decision.dart';
import 'package:butlery/models/tagging/tag_override_log_entry.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/tag_overrides_log_repository.dart';
import 'package:butlery/services/tagging/tag_editing_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/helpers/correction_reader.dart';

/// A real [TagOverridesLogRepository] subclass whose `save` never resolves, used
/// to prove the fire-and-forget capture can't block the synchronous edit result.
/// (A test double subclassing the concrete repo — NOT a mocktail Mock — so the
/// overridden body is legitimate.)
class _NeverCompletingLogRepository extends TagOverridesLogRepository {
  _NeverCompletingLogRepository() : super(firestore: FakeFirebaseFirestore());

  @override
  Future<void> save(TagOverrideLogEntry entry) => Completer<void>().future;
}

void main() {
  setUp(() => readRecipesAs(kViewerId));

  late TagEditingService service;
  TagOverridesLogRepository? logRepository;

  setUp(() {
    logRepository = null;
    service = TagEditingService(overridesLog: () => logRepository);
  });

  TagResult createTagResult({
    Map<String, TriState>? allergenStatus,
    Map<String, TriState>? dietaryStatus,
    Set<String>? tags,
    double coverage = 1.0,
    String version = kTagGeneratorVersion,
  }) {
    return TagResult(
      tags: tags ?? {'test-tag'},
      allergenStatus:
          allergenStatus ??
          {
            'gluten': TriState.contains,
            'dairy': TriState.free,
            'nuts': TriState.unknown,
          },
      dietaryStatus:
          dietaryStatus ??
          {
            'vegetarisk': TriState.free,
            'vegansk': TriState.contains,
          },
      coverage: coverage,
      unknownIngredients: [],
      generatorVersion: version,
      generatedAt: DateTime.now(),
    );
  }

  group('TagEditingService', () {
    group('applyAllergenOverride', () {
      test('requires confirmation when removing CONTAINS status', () {
        final recipe = RecipeBuilder().withTagResult(createTagResult()).build();

        final result = service.applyAllergenOverride(
          recipe: recipe,
          allergenKey: 'gluten',
          newStatus: TriState.free,
          editedBy: 'test_user',
        );

        expect(result.success, isFalse);
        expect(result.requiresConfirmation, isTrue);
        expect(result.allergenKey, 'gluten');
        expect(result.currentStatus, TriState.contains);
        expect(result.requestedStatus, TriState.free);
      });

      test('allows removing CONTAINS status when confirmed', () {
        final recipe = RecipeBuilder().withTagResult(createTagResult()).build();

        final result = service.applyAllergenOverride(
          recipe: recipe,
          allergenKey: 'gluten',
          newStatus: TriState.free,
          editedBy: 'test_user',
          userConfirmed: true,
        );

        expect(result.success, isTrue);
        expect(result.updatedRecipe, isNotNull);
        expect(
          result.updatedRecipe!.tagOverrides?.allergenOverrides['gluten'],
          TriState.free,
        );
      });

      test('allows setting FREE to CONTAINS without confirmation', () {
        final recipe = RecipeBuilder().withTagResult(createTagResult()).build();

        final result = service.applyAllergenOverride(
          recipe: recipe,
          allergenKey: 'dairy',
          newStatus: TriState.contains,
          editedBy: 'test_user',
        );

        expect(result.success, isTrue);
        expect(result.requiresConfirmation, isFalse);
        expect(
          result.updatedRecipe!.tagOverrides?.allergenOverrides['dairy'],
          TriState.contains,
        );
      });

      test('allows setting UNKNOWN to any status without confirmation', () {
        final recipe = RecipeBuilder().withTagResult(createTagResult()).build();

        final result = service.applyAllergenOverride(
          recipe: recipe,
          allergenKey: 'nuts',
          newStatus: TriState.free,
          editedBy: 'test_user',
        );

        expect(result.success, isTrue);
        expect(result.requiresConfirmation, isFalse);
      });

      test('tracks editedBy and timestamp', () {
        final recipe = RecipeBuilder().withTagResult(createTagResult()).build();

        final result = service.applyAllergenOverride(
          recipe: recipe,
          allergenKey: 'dairy',
          newStatus: TriState.contains,
          editedBy: 'test_user_123',
        );

        expect(result.success, isTrue);
        expect(
          result.updatedRecipe!.tagOverrides?.lastEditedBy,
          'test_user_123',
        );
        expect(
          result.updatedRecipe!.tagOverrides?.lastEditedAt,
          isNotNull,
        );
      });

      // BUT-1473: fire-and-forget capture of the correction into
      // `tag_overrides_log`.
      group('override capture (BUT-1473)', () {
        late FakeFirebaseFirestore decoyStore;

        // A decoy in the locator: the service must write to the repository it
        // was handed, never to whatever is registered.
        setUp(() {
          decoyStore = FakeFirebaseFirestore();
          GetIt.instance.registerSingleton<TagOverridesLogRepository>(
            TagOverridesLogRepository(firestore: decoyStore),
          );
        });

        tearDown(() async {
          await GetIt.instance.reset();
        });

        Future<void> drainFireAndForget() async {
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }

        test(
          'captures ONE log entry with the correct correction fields',
          () async {
            final fake = FakeFirebaseFirestore();
            logRepository = TagOverridesLogRepository(firestore: fake);

            final recipe = RecipeBuilder()
                .withId('recipe-42')
                .withTagResult(
                  TagResult(
                    tags: const {'test-tag'},
                    allergenStatus: const {'gluten': TriState.contains},
                    dietaryStatus: const {},
                    coverage: 1.0,
                    unknownIngredients: const [],
                    generatorVersion: '3.0.0',
                    generatedAt: DateTime.now(),
                    decisions: const [
                      TagDecision(
                        type: 'allergen',
                        key: 'gluten',
                        result: TriState.contains,
                        reason: "Ingredient 'vetemjöl' has property 'gluten'",
                        triggeringIngredients: ['vetemjöl', 'ströbröd'],
                      ),
                    ],
                  ),
                )
                .build();

            final result = service.applyAllergenOverride(
              recipe: recipe,
              allergenKey: 'gluten',
              newStatus: TriState.free,
              editedBy: 'chef_anna',
              userConfirmed: true,
            );

            expect(result.success, isTrue);

            await drainFireAndForget();

            final snapshot = await fake
                .collection(TagOverridesLogRepository.collectionName)
                .get();
            expect(snapshot.docs, hasLength(1));

            final data = snapshot.docs.first.data();
            expect(data['userId'], 'chef_anna');
            expect(data['recipeId'], 'recipe-42');
            expect(data['type'], 'allergen');
            expect(data['tag'], 'gluten');
            expect(data['direction'], 'contains->free');
            expect(
              data['triggeringIngredients'],
              ['vetemjöl', 'ströbröd'],
            );
            final decoy = await decoyStore
                .collection(TagOverridesLogRepository.collectionName)
                .get();
            expect(decoy.docs, isEmpty);
          },
        );

        test(
          'is a no-op that never throws when the link returns no repository',
          () async {
            final recipe = RecipeBuilder()
                .withTagResult(createTagResult())
                .build();

            final result = service.applyAllergenOverride(
              recipe: recipe,
              allergenKey: 'gluten',
              newStatus: TriState.free,
              editedBy: 'chef_anna',
              userConfirmed: true,
            );

            await drainFireAndForget();

            // The edit still applies; the missing logger is silently skipped.
            expect(result.success, isTrue);
            expect(
              result.updatedRecipe!.tagOverrides?.allergenOverrides['gluten'],
              TriState.free,
            );
            final decoy = await decoyStore
                .collection(TagOverridesLogRepository.collectionName)
                .get();
            expect(decoy.docs, isEmpty);
          },
        );

        test(
          'never blocks the edit — result returns without awaiting capture',
          () {
            // A repository whose save future never completes. If the edit
            // awaited capture, applyAllergenOverride could not return here.
            logRepository = _NeverCompletingLogRepository();

            final recipe = RecipeBuilder()
                .withTagResult(createTagResult())
                .build();

            final result = service.applyAllergenOverride(
              recipe: recipe,
              allergenKey: 'gluten',
              newStatus: TriState.free,
              editedBy: 'chef_anna',
              userConfirmed: true,
            );

            expect(result.success, isTrue);
            expect(result.updatedRecipe, isNotNull);
            expect(
              result.updatedRecipe!.tagOverrides?.allergenOverrides['gluten'],
              TriState.free,
            );
          },
        );
      });
    });

    group('applyDietaryOverride', () {
      test('applies dietary override without confirmation', () {
        final recipe = RecipeBuilder().withTagResult(createTagResult()).build();

        final result = service.applyDietaryOverride(
          recipe: recipe,
          dietaryKey: 'vegetarisk',
          newStatus: TriState.contains,
          editedBy: 'test_user',
        );

        expect(result.success, isTrue);
        expect(
          result.updatedRecipe!.tagOverrides?.dietaryOverrides['vegetarisk'],
          TriState.contains,
        );
      });
    });

    group('addTag', () {
      test('adds a user-defined tag', () {
        final recipe = RecipeBuilder()
            .withTagResult(createTagResult(tags: {'original-tag'}))
            .build();

        final result = service.addTag(
          recipe: recipe,
          tag: 'user-tag',
          editedBy: 'test_user',
        );

        expect(result.success, isTrue);
        expect(
          result.updatedRecipe!.tagOverrides?.addedTags.contains('user-tag'),
          isTrue,
        );
      });

      test('removes tag from removedTags when adding', () {
        final recipe = RecipeBuilder()
            .withTagResult(createTagResult())
            .withTagOverrides(
              const TagOverrides(
                removedTags: {'removed-tag'},
              ),
            )
            .build();

        final result = service.addTag(
          recipe: recipe,
          tag: 'removed-tag',
          editedBy: 'test_user',
        );

        expect(result.success, isTrue);
        expect(
          result.updatedRecipe!.tagOverrides?.removedTags.contains(
            'removed-tag',
          ),
          isFalse,
        );
        expect(
          result.updatedRecipe!.tagOverrides?.addedTags.contains('removed-tag'),
          isTrue,
        );
      });
    });

    group('removeTag', () {
      test('removes a tag from display', () {
        final recipe = RecipeBuilder()
            .withTagResult(createTagResult(tags: {'auto-tag'}))
            .build();

        final result = service.removeTag(
          recipe: recipe,
          tag: 'auto-tag',
          editedBy: 'test_user',
        );

        expect(result.success, isTrue);
        expect(
          result.updatedRecipe!.tagOverrides?.removedTags.contains('auto-tag'),
          isTrue,
        );
      });
    });

    group('clearAllOverrides', () {
      test('clears all overrides', () {
        final recipe = RecipeBuilder()
            .withTagResult(createTagResult())
            .withTagOverrides(
              const TagOverrides(
                allergenOverrides: {'gluten': TriState.free},
                dietaryOverrides: {'vegansk': TriState.free},
                addedTags: {'user-tag'},
                removedTags: {'auto-tag'},
              ),
            )
            .build();

        final result = service.clearAllOverrides(
          recipe: recipe,
          editedBy: 'test_user',
        );

        expect(result.success, isTrue);
        final overrides = result.updatedRecipe!.tagOverrides;
        expect(overrides?.allergenOverrides, isEmpty);
        expect(overrides?.dietaryOverrides, isEmpty);
        expect(overrides?.addedTags, isEmpty);
        expect(overrides?.removedTags, isEmpty);
      });
    });

    group('getEffectiveAllergenStatus', () {
      test('returns auto-generated status when no override', () {
        final recipe = RecipeBuilder().withTagResult(createTagResult()).build();

        final status = service.getEffectiveAllergenStatus(recipe, 'gluten');
        expect(status, TriState.contains);
      });

      test('returns override status when present', () {
        final recipe = RecipeBuilder()
            .withTagResult(createTagResult())
            .withTagOverrides(
              const TagOverrides(
                allergenOverrides: {'gluten': TriState.free},
              ),
            )
            .build()
            .correctedBy();

        final status = service.getEffectiveAllergenStatus(recipe, 'gluten');
        expect(status, TriState.free);
      });
    });

    group('a FREE that is not trusted', () {
      Recipe withTags({
        double coverage = 1.0,
        String version = kTagGeneratorVersion,
        TagOverrides? overrides,
      }) {
        var builder = RecipeBuilder().withTagResult(
          createTagResult(
            allergenStatus: {'gluten': TriState.free},
            dietaryStatus: {'vegetarisk': TriState.free},
            coverage: coverage,
            version: version,
          ),
        );
        if (overrides != null) builder = builder.withTagOverrides(overrides);
        return builder.build().correctedBy();
      }

      test('a fresh, fully covered FREE stays FREE', () {
        final recipe = withTags();

        expect(
          service.getEffectiveAllergenStatus(recipe, 'gluten'),
          TriState.free,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegetarisk'),
          TriState.free,
        );
      });

      test('a stale FREE reads UNKNOWN', () {
        final recipe = withTags(version: '1.0.0');

        expect(
          service.getEffectiveAllergenStatus(recipe, 'gluten'),
          TriState.unknown,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegetarisk'),
          TriState.unknown,
        );
      });

      test('a FREE below full coverage reads UNKNOWN', () {
        final recipe = withTags(coverage: 0.85);

        expect(
          service.getEffectiveAllergenStatus(recipe, 'gluten'),
          TriState.unknown,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegetarisk'),
          TriState.unknown,
        );
      });

      test('a manual FREE override wins even on a stale result', () {
        final recipe = withTags(
          version: '1.0.0',
          coverage: 0.5,
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.free},
            dietaryOverrides: {'vegetarisk': TriState.free},
          ),
        );

        expect(
          service.getEffectiveAllergenStatus(recipe, 'gluten'),
          TriState.free,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegetarisk'),
          TriState.free,
        );
      });
    });

    group('with a missing baked-in part', () {
      const missing = [
        EmbeddedPart(
          heading: 'Sås',
          sourceTitle: 'Sås',
          status: EmbeddedPartStatus.missing,
        ),
      ];
      const ready = [
        EmbeddedPart(
          heading: 'Sås',
          sourceTitle: 'Sås',
          status: EmbeddedPartStatus.ready,
        ),
      ];

      Recipe dish({TagOverrides? overrides, List<EmbeddedPart>? parts}) {
        var builder = RecipeBuilder().withTagResult(
          createTagResult(
            allergenStatus: {
              'gluten': TriState.free,
              'dairy': TriState.contains,
            },
            dietaryStatus: {
              'vegetarisk': TriState.free,
              'vegansk': TriState.contains,
            },
          ),
        );
        if (overrides != null) builder = builder.withTagOverrides(overrides);
        return builder.build().copyWith(embeddedParts: parts).correctedBy();
      }

      test('auto FREE allergen and diet read UNKNOWN, CONTAINS stays', () {
        final recipe = dish(parts: missing);

        expect(
          service.getEffectiveAllergenStatus(recipe, 'gluten'),
          TriState.unknown,
        );
        expect(
          service.getEffectiveAllergenStatus(recipe, 'dairy'),
          TriState.contains,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegetarisk'),
          TriState.unknown,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegansk'),
          TriState.contains,
        );
      });

      test('the same dish with only a ready part keeps FREE', () {
        final recipe = dish(parts: ready);

        expect(
          service.getEffectiveAllergenStatus(recipe, 'gluten'),
          TriState.free,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegetarisk'),
          TriState.free,
        );
      });

      test('a manual FREE override does not win; a manual CONTAINS does', () {
        final recipe = dish(
          parts: missing,
          overrides: const TagOverrides(
            allergenOverrides: {
              'dairy': TriState.free,
              'gluten': TriState.contains,
            },
            dietaryOverrides: {
              'vegansk': TriState.free,
              'vegetarisk': TriState.contains,
            },
          ),
        );

        expect(
          service.getEffectiveAllergenStatus(recipe, 'dairy'),
          TriState.unknown,
        );
        expect(
          service.getEffectiveAllergenStatus(recipe, 'gluten'),
          TriState.contains,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegansk'),
          TriState.unknown,
        );
        expect(
          service.getEffectiveDietaryStatus(recipe, 'vegetarisk'),
          TriState.contains,
        );
      });

      test('getEffectiveTagData holds no FREE, auto or overridden', () {
        final data = service.getEffectiveTagData(
          dish(
            parts: missing,
            overrides: const TagOverrides(
              allergenOverrides: {'dairy': TriState.free},
            ),
          ),
        );

        expect(data.allergenStatus, {
          'gluten': TriState.unknown,
          'dairy': TriState.unknown,
        });
        expect(data.dietaryStatus, {
          'vegetarisk': TriState.unknown,
          'vegansk': TriState.contains,
        });
      });
    });

    group('getEffectiveTags', () {
      test('merges auto-generated and user tags', () {
        final recipe = RecipeBuilder()
            .withTagResult(createTagResult(tags: {'auto-tag-1', 'auto-tag-2'}))
            .withTagOverrides(
              const TagOverrides(
                addedTags: {'user-tag'},
                removedTags: {'auto-tag-2'},
              ),
            )
            .build();

        final tags = service.getEffectiveTags(recipe);
        expect(tags, contains('auto-tag-1'));
        expect(tags, contains('user-tag'));
        expect(tags, isNot(contains('auto-tag-2')));
      });
    });

    group('hasManualEdits', () {
      test('returns false when no overrides', () {
        final recipe = RecipeBuilder().withTagResult(createTagResult()).build();

        expect(service.hasManualEdits(recipe), isFalse);
      });

      test('returns true when overrides exist', () {
        final recipe = RecipeBuilder()
            .withTagResult(createTagResult())
            .withTagOverrides(
              const TagOverrides(
                allergenOverrides: {'gluten': TriState.free},
              ),
            )
            .build()
            .correctedBy();

        expect(service.hasManualEdits(recipe), isTrue);
      });
    });

    group('getEffectiveTagData', () {
      test('merges all tag data with overrides', () {
        final recipe = RecipeBuilder()
            .withTagResult(
              createTagResult(
                tags: {'auto-tag'},
                allergenStatus: {'gluten': TriState.contains},
                dietaryStatus: {'vegetarisk': TriState.free},
              ),
            )
            .withTagOverrides(
              const TagOverrides(
                allergenOverrides: {'gluten': TriState.unknown},
                addedTags: {'user-tag'},
              ),
            )
            .build()
            .correctedBy();

        final data = service.getEffectiveTagData(recipe);

        expect(data.tags, contains('auto-tag'));
        expect(data.tags, contains('user-tag'));
        expect(data.allergenStatus['gluten'], TriState.unknown);
        expect(data.dietaryStatus['vegetarisk'], TriState.free);
        expect(data.hasManualEdits, isTrue);
      });

      test('returns empty data when no tagResult', () {
        final recipe = RecipeBuilder().build();

        final data = service.getEffectiveTagData(recipe);

        expect(data.tags, isEmpty);
        expect(data.allergenStatus, isEmpty);
        expect(data.hasManualEdits, isFalse);
      });
    });
  });
}
