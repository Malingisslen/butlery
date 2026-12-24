/// P5-U27b: suggestions to someone else's shared recipe, for 7 days.
///
/// RealtimeSyncService stores the suggestion when a
/// non-owner's edit meets the owner's; this service lists the ones still kept
/// and carries out the owner's decision.
///
/// Q6-08 = A (produktbeslut 2026-09-27): a member
/// never writes someone else's recipe. Every edit a member saves in the
/// recipe editor becomes a suggestion here ([suggestEdit]), not only the one
/// that meets the owner's save. Q6-07 = B: a member has at most one pending
/// suggestion per recipe. Q6-12 = B (produktbeslut 2026-09-27b): a new edit
/// while one waits replaces the waiting one, under the same id, and both
/// people are told; nothing else is discarded.
///
/// Which recipe a suggestion is taken into: the owner's own recipe in their
/// library (users/{owner}/recipes/{id}, the one recipe detail shows and the
/// only one firestore.rules lets the owner alone write) when the owner has
/// it, otherwise the recipe's realtime resource, where P5-U27b's conflict
/// path made it.
///
/// Accepting writes the suggested content onto the recipe as the owner. Into
/// the library recipe it takes the text content only (title, description,
/// ingredients, steps, portions, time and meal type) and keeps everything
/// else, sharing included. Into the realtime resource it goes on top of the
/// current version's edit counter so it wins the next comparison
/// (RealtimeSyncService.recoverLocalVersion), and keeps who the recipe is
/// shared with as it is now: a suggestion never changes access. Dismissing
/// writes nothing to the recipe.
library;

import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/realtime/realtime_recipe.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/models/recipe_suggestion_changes.dart';
import 'package:butlery/models/tagging/allergen_diet_tag.dart';
import 'package:butlery/repositories/interfaces/recipe_suggestion_repository.dart';
import 'package:butlery/services/realtime/overwritten_version_service.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/services/recipe_suggestion_content.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';

/// Thrown when the recipe a suggestion is for no longer exists or is no
/// longer shared, so there is nothing to accept it into. The suggestion is
/// left as it was.
class RecipeSuggestionTargetMissing implements Exception {
  const RecipeSuggestionTargetMissing(this.recipeId);

  final String recipeId;

  @override
  String toString() => 'RecipeSuggestionTargetMissing($recipeId)';
}

/// Q6-12 = B: the suggester replaced [suggestionId] after the owner opened
/// it, so the owner's decision would be about content that is no longer the
/// suggestion. Nothing is written; the owner opens it again to see the new
/// one.
class RecipeSuggestionChanged implements Exception {
  const RecipeSuggestionChanged(this.suggestionId);

  final String suggestionId;

  @override
  String toString() => 'RecipeSuggestionChanged($suggestionId)';
}

/// The suggestion was made with nothing changed, so there is nothing to send.
class RecipeSuggestionEmpty implements Exception {
  const RecipeSuggestionEmpty();
}

/// A suggestion may not add or remove a tag about an allergen or a diet: only
/// the owner's own judgement of the recipe counts there.
class RecipeSuggestionTagRefused implements Exception {
  const RecipeSuggestionTagRefused();
}

/// The suggested photo could not be copied to the owner, so nothing was taken
/// in: its file goes when the suggestion does, and the recipe would lose it.
class RecipeSuggestionPhotoFailed implements Exception {
  const RecipeSuggestionPhotoFailed();
}

/// Reads the signed-in owner's own recipe [recipeId] from their library, or
/// null when they do not have it.
typedef OwnRecipeReader = Future<Recipe?> Function(String recipeId);

/// Writes the signed-in owner's own recipe, the way their own editor does.
/// Throws when the write did not go through.
typedef OwnRecipeWriter = Future<void> Function(Recipe recipe);

/// Reads [ownerId]'s recipe [recipeId] as it is shared with the signed-in
/// user, through the read path firestore.rules gives a member, or null when
/// it cannot be read.
typedef SharedRecipeReader =
    Future<Recipe?> Function({
      required String ownerId,
      required String recipeId,
    });

class RecipeSuggestionService {
  RecipeSuggestionService({
    required RecipeSuggestionRepository repository,
    required RealtimeSyncService syncService,
    OwnRecipeReader? readOwnRecipe,
    OwnRecipeWriter? writeOwnRecipe,
    SharedRecipeReader? readSharedRecipe,
    bool Function()? invitationsOn,
    RecipePhotoCopier? Function()? photoCopier,
  }) : _repository = repository,
       _sync = syncService,
       _readOwn = readOwnRecipe,
       _writeOwn = writeOwnRecipe,
       _readShared = readSharedRecipe,
       _invitationsOn = invitationsOn,
       _photoCopier = photoCopier;

  final RecipeSuggestionRepository _repository;
  final RealtimeSyncService _sync;
  final OwnRecipeReader? _readOwn;
  final OwnRecipeWriter? _writeOwn;
  final SharedRecipeReader? _readShared;
  final bool Function()? _invitationsOn;
  final RecipePhotoCopier? Function()? _photoCopier;

  /// Copies made for a suggestion that was not marked as used, so that trying
  /// again adds no second photo. Keyed on the photo too: a suggestion keeps its
  /// id when its maker replaces it with another photo.
  final Map<(String, String), String> _photoCopies = {};

  /// Whether suggestions list what they change (BUT-2660).
  bool get listsChanges => _invitationsOn?.call() ?? false;

  /// What [suggestion] lists as changed, or null when it carries the whole
  /// text of the recipe, as every suggestion does while invitations are off.
  RecipeSuggestionChanges? changesOf(RecipeSuggestion suggestion) =>
      listsChanges ? RecipeSuggestionChanges.of(suggestion.suggestion) : null;

  /// The fields a suggestion carries into the owner's library recipe, and
  /// the ones the suggestion view compares, in the order it shows them.
  /// Identity, sharing, images, tags, ratings and cook counts stay the
  /// owner's.
  static const List<String> contentFields = [
    'title',
    'description',
    'ingredients',
    'instructions',
    'portions',
    'timeMinutes',
    'mealType',
  ];

  /// Q6-08 = A: [suggesterId]'s edit of [ownerId]'s recipe, saved from the
  /// recipe editor, becomes a pending suggestion; nothing is written to the
  /// recipe. When the member already has one waiting for this recipe, the
  /// edit replaces it (Q6-12 = B) and the result says so
  /// ([RecipeSuggestion.wasReplaced]). Throws whatever the store throws when
  /// it cannot be kept.
  ///
  /// With [original], the invited copy the form was opened with, the
  /// suggestion says what it changes and carries nothing the suggester keeps
  /// for themselves.
  Future<RecipeSuggestion> suggestEdit({
    required Recipe edited,
    required String ownerId,
    required String suggesterId,
    Recipe? original,
  }) async {
    final changes = original == null ? null : _changesToSend(original, edited);
    final shaped = RealtimeRecipe.fromRecipe(
      recipe: changes == null
          ? edited
          : RecipeSuggestionContent.forOwner(edited),
      ownerId: ownerId,
      ownerDisplayName: '',
    ).copyWithMetadata(lastEditedBy: suggesterId);
    return _repository.keepOrReplace(
      recipeId: edited.id,
      ownerId: ownerId,
      suggesterId: suggesterId,
      suggestion: {...shaped.toFirestore(), ...?changes?.toMap()},
    );
  }

  RecipeSuggestionChanges _changesToSend(Recipe original, Recipe edited) {
    // The invitations went off with the form open; without a list the owner
    // would take in every field.
    if (!listsChanges) throw StateError('Recipe invitations are off');
    final changes = RecipeSuggestionChanges.between(original, edited);
    if ([
      ...changes.tagsAdded,
      ...changes.tagsRemoved,
    ].any(isAllergenOrDietTag)) {
      throw const RecipeSuggestionTagRefused();
    }
    if (changes.isEmpty) throw const RecipeSuggestionEmpty();
    return changes;
  }

  /// The suggestions the signed-in user made to [recipeId] that are still
  /// kept, newest first. Decided ones stay listed until their 7 days end, so
  /// the suggester can see what became of them.
  Stream<List<RecipeSuggestion>> watchMine(String recipeId) =>
      _repository.watchMine(recipeId).map(stillKept);

  /// The pending suggestions others made to the signed-in user's recipe
  /// [recipeId], newest first. Only these ask the owner for a decision.
  Stream<List<RecipeSuggestion>> watchPendingToMe(String recipeId) =>
      _repository
          .watchToMe(recipeId)
          .map(
            (rows) => [
              for (final s in stillKept(rows))
                if (s.isPending) s,
            ],
          );

  /// The name to show for who made [suggestion], or empty when it is not
  /// known. Resolved from [RecipeSuggestion.suggesterId], which
  /// firestore.rules pins to the writer's own account, through the signed-in
  /// user's friends (the people a recipe is shared with); never from text the
  /// suggester stored, so a member cannot pose as someone else.
  static String suggesterNameOf(
    RecipeSuggestion suggestion,
    FriendsReader? friends,
  ) {
    if (friends == null) return '';
    for (final f in friends.friendsList) {
      if (f.uid == suggestion.suggesterId) return f.displayName.trim();
    }
    return '';
  }

  /// [rows] without those whose 7 days have passed at [clock.now]. The app
  /// stops offering a suggestion at its expiry even before the TTL sweep.
  static List<RecipeSuggestion> stillKept(List<RecipeSuggestion> rows) {
    final now = clock.now();
    return [
      for (final s in rows)
        if (s.isKeptAt(now)) s,
    ];
  }

  /// What [suggestion] changes against the recipe as it is now, field by
  /// field over [contentFields]. Throws [RecipeSuggestionTargetMissing] when
  /// the recipe is gone.
  ///
  /// On the suggester's device the recipe is not in their own library, and
  /// a recipe shared from the owner's library has no realtime resource. So
  /// when the own library misses, the owner's recipe is read as it is shared
  /// with this user (UnifiedRecipeService.fetchFriendRecipe) before the
  /// realtime resource is tried.
  Future<ConflictDiff> diffAgainstLive(RecipeSuggestion suggestion) async {
    final target = await _target(
      suggestion.recipeId,
      sharedBy: suggestion.ownerId,
    );
    final changes = changesOf(suggestion);
    if (changes != null) {
      final own = target.own;
      if (own == null) throw RecipeSuggestionTargetMissing(suggestion.recipeId);
      return RecipeSuggestionContent.diff(
        own,
        _suggested(suggestion),
        changes,
        photo: suggestedPhoto(suggestion),
      );
    }
    final current = target.own ?? _recipeOf(target.live!);
    if (current == null) {
      return ConflictDiff.fromMaps(
        suggestion.suggestion,
        target.live!.toFirestore(),
      );
    }
    final suggested = _suggested(suggestion);
    return RecipeSuggestionContent.textDiff(
      current,
      // As accepting writes each: the library recipe keeps what is not text.
      target.own == null
          ? suggested
          : RecipeSuggestionContent.taken(current, suggested, null),
    );
  }

  /// The photo [suggestion] suggests: a file its maker uploaded for a
  /// suggestion, never any other link that may stand in the row.
  String? suggestedPhoto(RecipeSuggestion suggestion) {
    if (changesOf(suggestion)?.fields.contains(RecipeSuggestionChanges.photo) !=
        true) {
      return null;
    }
    return _suggested(suggestion).imageUrls
        .where(
          (url) => RecipePhotoCopier.isSuggestionPhotoOf(
            url,
            suggestion.suggesterId,
          ),
        )
        .firstOrNull;
  }

  /// Q6-12 = B: refuses a decision on [suggestion] when the suggester has
  /// replaced it since the owner read it, so the owner never takes in or
  /// dismisses content they did not see. Throws [RecipeSuggestionChanged].
  Future<void> _ensureUnchanged(RecipeSuggestion suggestion) async {
    final rows = await _repository.watchToMe(suggestion.recipeId).first;
    final now = rows.where((s) => s.id == suggestion.id).firstOrNull;
    if (now != null && now.replacedAt != suggestion.replacedAt) {
      throw RecipeSuggestionChanged(suggestion.id);
    }
  }

  /// The owner accepts [suggestion]: its content becomes the recipe's, with
  /// the sharing the recipe has now, and the row records the decision.
  /// Throws [RecipeSuggestionChanged] when it was replaced after it was read.
  Future<void> accept(RecipeSuggestion suggestion) async {
    await _ensureUnchanged(suggestion);
    final target = await _target(suggestion.recipeId);
    final own = target.own;
    final changes = changesOf(suggestion);
    if (own != null) {
      await _takeIn(suggestion, own, changes);
    } else if (changes != null) {
      throw RecipeSuggestionTargetMissing(suggestion.recipeId);
    } else {
      final suggested = RealtimeRecipe.fromMap(
        suggestion.recipeId,
        suggestion.suggestion,
      );
      await _sync.recoverLocalVersion<RealtimeResource>(
        OverwrittenVersionService.withSharingOf(suggested, target.live!),
      );
    }
    await _repository.decide(suggestion.id, RecipeSuggestionStatus.accepted);
    _photoCopies.removeWhere((key, _) => key.$1 == suggestion.id);
  }

  Future<void> _takeIn(
    RecipeSuggestion suggestion,
    Recipe own,
    RecipeSuggestionChanges? changes,
  ) async {
    var taken = RecipeSuggestionContent.taken(
      own,
      _suggested(suggestion),
      changes,
    );
    final photo = suggestedPhoto(suggestion);
    final copyKey = (suggestion.id, photo.orEmpty());
    final copy = photo == null
        ? null
        : _photoCopies[copyKey] ??= await _copyPhoto(photo, suggestion.ownerId);
    final isNewPhoto = copy != null && !own.imageUrls.contains(copy);
    if (isNewPhoto) {
      taken = Recipe(
        // Without a thumbnail the app shows the first photo, now the new one.
        core: taken.core.copyWith(
          imageUrls: [copy, ...own.imageUrls],
          thumbnailUrl: null,
        ),
        type: taken.type,
        socialData: taken.socialData,
        realtimeData: taken.realtimeData,
        offlineData: taken.offlineData,
        rev: taken.rev,
      );
    }
    try {
      await _writeOwn!(taken);
    } catch (_) {
      // A copy the recipe already shows, from a try whose decision was not
      // recorded, is the owner's photo.
      if (isNewPhoto) {
        _photoCopies.remove(copyKey);
        unawaited(_photoCopier?.call()?.discardPhoto(copy));
      }
      rethrow;
    }
  }

  Future<String> _copyPhoto(String photo, String ownerId) async {
    final copy = await _photoCopier?.call()?.copyPhoto(photo, userId: ownerId);
    if (copy == null) throw const RecipeSuggestionPhotoFailed();
    return copy;
  }

  /// The owner dismisses [suggestion]. Nothing is written to the recipe.
  /// Throws [RecipeSuggestionChanged] when it was replaced after it was read.
  Future<void> dismiss(RecipeSuggestion suggestion) async {
    await _ensureUnchanged(suggestion);
    await _repository.decide(
      suggestion.id,
      RecipeSuggestionStatus.dismissed,
    );
  }

  static Recipe _suggested(RecipeSuggestion suggestion) =>
      RealtimeRecipe.fromMap(suggestion.recipeId, suggestion.suggestion).recipe;

  /// The title [suggestion] gives the recipe.
  static String titleOf(RecipeSuggestion suggestion) =>
      _suggested(suggestion).title;

  static Recipe? _recipeOf(RealtimeResource live) =>
      live is RealtimeRecipe ? live.recipe : null;

  /// The owner's library recipe when they have it and it can be written,
  /// otherwise the active realtime resource. With [sharedBy] (reading only,
  /// never for a write) the recipe [sharedBy] shares with this user is tried
  /// between the two.
  Future<({Recipe? own, RealtimeResource? live})> _target(
    String recipeId, {
    String? sharedBy,
  }) async {
    final readOwn = _readOwn;
    if (readOwn != null && _writeOwn != null) {
      final own = await readOwn(recipeId);
      if (own != null) return (own: own, live: null);
    }
    final readShared = _readShared;
    if (readShared != null && sharedBy != null && sharedBy.isNotEmpty) {
      final shared = await readShared(ownerId: sharedBy, recipeId: recipeId);
      if (shared != null) return (own: shared, live: null);
    }
    final current = await _sync.fetchLatestResource<RealtimeResource>(
      recipeId,
    );
    if (current == null || !current.isActive) {
      throw RecipeSuggestionTargetMissing(recipeId);
    }
    return (own: null, live: current);
  }
}
