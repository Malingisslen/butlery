import 'dart:async';

import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe/received_recipe_invitation.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/invited_recipe_mapper.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

class _Flags extends Mock implements FeatureFlagService {}

/// The invitations gate of a finished build, following [isOn] at each ask.
RecipeInvitationsGate invitationsGate(bool Function() isOn) {
  final flags = _Flags();
  when(
    () => flags.isEnabled(FeatureFlags.enableRecipeInvitations),
  ).thenAnswer((_) => isOn());
  return RecipeInvitationsGate(featureFlags: () => flags, complete: true);
}

/// The reading copy the server keeps of [ownerId]'s recipe [id], read by the
/// production mapper.
Recipe invitedRecipe(
  String id, {
  String ownerId = 'anna',
  String ownerName = 'Anna',
  String? title,
  List<String> ingredients = const ['2 dl mjöl'],
  Map<String, TriState>? allergens,
  String version = kTagGeneratorVersion,
  Map<String, TriState> corrections = const {},
  DateTime? correctedAt,
  bool isFavorite = false,
  int cookCount = 0,
  DateTime? lastCookedAt,
  String mealType = 'Middag',
}) => invitedRecipeFrom('${ownerId}_$id', {
  'ownerId': ownerId,
  'recipeId': id,
  'ownerDisplayName': ownerName,
  'state': 'active',
  'core': {
    'title': title ?? id,
    'createdAt': DateTime.utc(2026, 11).toIso8601String(),
    'ingredients': ingredients,
    'instructions': ['Blanda'],
    'mealType': mealType,
    if (allergens != null)
      'tagResult': TagResult(
        tags: const {},
        allergenStatus: allergens,
        dietaryStatus: const {},
        coverage: 1,
        generatedAt: DateTime(2026),
        generatorVersion: version,
      ).toFirestore(),
    if (corrections.isNotEmpty)
      'tagOverrides': TagOverrides(
        allergenOverrides: corrections,
        allergenEditedAt: {
          for (final key in corrections.keys)
            key: correctedAt ?? DateTime.utc(2026, 12, 1),
        },
      ).toJson(),
  },
  'mine': {
    'isFavorite': isFavorite,
    'cookCount': cookCount,
    'lastCookedAt': lastCookedAt?.toIso8601String(),
  },
})!;

/// The active copies as the test sends them, and how often they are listened to.
class FakeInvitedRecipes extends Fake implements InvitedRecipeRepository {
  final List<StreamController<List<Recipe>>> _streams = [];

  /// How many times the copies have been asked for.
  int get asked => _streams.length;

  /// How many are listening now.
  int get listening => _streams.where((s) => s.hasListener).length;

  @override
  Stream<List<Recipe>> watchActive() {
    final stream = StreamController<List<Recipe>>(sync: true);
    _streams.add(stream);
    return stream.stream;
  }

  final List<StreamController<Map<String, SentRecipeInvitations>>> _sent = [];

  /// How many times the invitations the user has sent have been asked for.
  int get askedSent => _sent.length;

  /// How many are listening to them now.
  int get listeningSent => _sent.where((s) => s.hasListener).length;

  @override
  Stream<Map<String, SentRecipeInvitations>> watchSent() {
    final stream = StreamController<Map<String, SentRecipeInvitations>>(
      sync: true,
    );
    _sent.add(stream);
    return stream.stream;
  }

  void deliverSent(Map<String, SentRecipeInvitations> byRecipe) =>
      _sent.last.add(byRecipe);
  void failSent(Object error) => _sent.last.addError(error);

  /// What was written to the user's own part, in order, and what to refuse it
  /// with.
  final List<String> writes = [];
  Object? refusal;

  void _write(String what) {
    if (refusal case final refusal?) throw refusal;
    writes.add(what);
  }

  @override
  Future<void> withdraw({
    required String recipeId,
    required String userId,
  }) async => _write('withdraw $recipeId $userId');

  @override
  Future<void> withdrawGroup({
    required String recipeId,
    required String groupId,
  }) async => _write('withdrawGroup $recipeId $groupId');

  @override
  Future<void> setFavorite(String copyId, {required bool isFavorite}) async =>
      _write('$copyId favourite $isFavorite');

  @override
  Future<void> setPersonalTags(
    String copyId,
    List<RecipePersonalTag> tags,
  ) async => _write('$copyId tags ${[for (final t in tags) t.name]}');

  @override
  Future<int> renamePersonalTag(String tagId, String newName) async {
    _write('rename $tagId $newName');
    return 1;
  }

  @override
  Future<int> removePersonalTag(String tagId) async {
    _write('remove $tagId');
    return 1;
  }

  @override
  Future<int> replacePersonalTag(
    String fromTagId,
    String toTagId,
    Map<String, dynamic> toTagRichEntry,
  ) async {
    _write('replace $fromTagId ${toTagRichEntry['tagId']}');
    return 1;
  }

  final List<StreamController<List<ReceivedRecipeInvitation>>> _received = [];

  /// How many times the waiting invitations have been asked for.
  int get askedReceived => _received.length;

  @override
  Stream<List<ReceivedRecipeInvitation>> watchReceived() {
    final stream = StreamController<List<ReceivedRecipeInvitation>>(sync: true);
    _received.add(stream);
    return stream.stream;
  }

  void deliverReceived(List<ReceivedRecipeInvitation> invitations) =>
      _received.last.add(invitations);

  @override
  Future<AcceptedRecipeInvitation> accept(String invitationId) async {
    _write('accept $invitationId');
    return AcceptedRecipeInvitation(
      copyId: 'anna_r1',
      ownerId: 'anna',
      recipeId: 'r1',
    );
  }

  @override
  Future<void> decline(String invitationId) async =>
      _write('decline $invitationId');

  @override
  Future<void> leave({
    required String recipeId,
    required String ownerId,
  }) async => _write('leave ${ownerId}_$recipeId');

  void deliver(List<Recipe> recipes) => _streams.last.add(recipes);

  void fail(Object error) => _streams.last.addError(error);
}
