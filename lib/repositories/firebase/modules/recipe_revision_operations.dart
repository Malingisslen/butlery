/// BUT-2213: the recipe's revision, the top-level `rev` field, for the
/// recipe repository.
///
/// A whole recipe save raises it by one. A queued save from the offline
/// queue also says which revision it was built on, and is written only if
/// the server is still there; otherwise the server's recipe comes back as a
/// [RecipeRevisionConflictException] and nothing is written.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tag_result_choice.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/firebase/modules/removed_recipe_tags.dart';
import 'package:butlery/services/parsing/sanitizers/recipe_sanitizer.dart';
import 'package:butlery/utils/text/ingredient_processor.dart';

/// The server's recipe at [ref], with the data it was read from, once
/// [checkOwner] has let the signed-in user through. Throws when it is missing.
Future<({Recipe server, Map<String, dynamic> data})> readOwnedRecipe(
  Transaction tx,
  DocumentReference<Map<String, dynamic>> ref,
  Future<void> Function(Recipe existing) checkOwner,
) async {
  final snap = await tx.get(ref);
  final data = snap.data();
  if (!snap.exists || data == null) {
    throw ResourceNotFoundException(
      'Recipe not found',
      resourceType: 'recipe',
      resourceId: ref.id,
    );
  }
  final server = Recipe.fromMap(snap.id, data);
  await checkOwner(server);
  return (server: server, data: data);
}

class RecipeRevisionOperations {
  RecipeRevisionOperations({
    required this.firestore,
    required this.toFirestore,
    required this.checkOwner,
  });

  final FirebaseFirestore firestore;

  /// The repository's serializer, so every write goes through its
  /// sanitizing chokepoint (BUT-1819).
  final Map<String, dynamic> Function(Recipe recipe) toFirestore;

  /// Throws unless the signed-in user owns [existing], the server's copy.
  final Future<void> Function(Recipe existing) checkOwner;

  static const String revField = 'rev';

  /// Fields a content save leaves as the server has them (BUT-2654): only the
  /// share, member and unshare operations change them. A save made from an
  /// older copy would otherwise bring back someone a block or an erasure has
  /// taken out, since those do not raise the revision.
  static const List<String> _sharingFields = ['type', 'socialData'];

  static const String _coreField = 'core';

  /// The parts of `core` something other than a recipe save writes: cooking,
  /// the rating functions, the family's and owner's own verdicts and "Ta med
  /// nästa vecka". A content save takes them from the server's document.
  static const List<String> _othersCoreFields = [
    'cookCount',
    'lastCookedAt',
    'undoneCookEventId',
    'ratingCount',
    'averageRating',
    'ratingDistribution',
    'lastRatedAt',
    'familyAverage',
    'familyRatingCount',
    'familyLowest',
    'ownLatestStars',
    'nextWeekAt',
  ];

  /// [entity] as it is saved: sanitized, with its ingredients normalized when
  /// they need it (MODUL1 Phase 3).
  static Recipe prepare(Recipe entity) {
    final sanitized = sanitizeRecipeText(entity);
    if (!IngredientProcessor.needsNormalization(sanitized)) return sanitized;
    return sanitized.copyWith(
      ingredientsNormalized: IngredientProcessor.normalizeIngredientsForRecipe(
        sanitized.core.ingredients,
      ),
      // A new time on each send would make a repeated one look like an edit.
      updatedAt: sanitized.updatedAt,
    );
  }

  static const String _tagResultField = 'tagResult';
  static const String _generatedAtField = 'generatedAt';
  static const String _onProfileField = 'showOnProfile';
  static const String _onProfileAtField = 'showOnProfileChangedAt';

  /// What a save of [recipe] writes over [existing], field by field, raising
  /// the revision without reading it. A missing revision counts as 0, so the
  /// first raise gives 1.
  ///
  /// BUT-2682: a field the save leaves to others is not named at all, so the
  /// write cannot undo it, not even when it waited in Firestore's own queue.
  Map<String, dynamic> contentPatch(Recipe recipe, Recipe existing) {
    final sent = toFirestore(recipe);
    final stored = _coreOf(toFirestore(existing));
    final core = _withMark(_coreOf(sent), stored);
    final left = _leftToServer(core, stored);
    return {
      for (final MapEntry(:key, :value) in _contentOf(sent).entries)
        if (key != _coreField) key: value,
      for (final MapEntry(:key, :value) in core.entries)
        if (!left.contains(key)) '$_coreField.$key': value,
      // A field the recipe no longer has is taken off, as a whole write does.
      for (final key in stored.keys)
        if (!core.containsKey(key) && !left.contains(key))
          '$_coreField.$key': FieldValue.delete(),
      revField: FieldValue.increment(1),
    };
  }

  /// The keys of `core` a save of [sent] leaves as the server has them, given
  /// [stored], the server's core through the same serializer.
  static Set<String> _leftToServer(
    Map<String, dynamic> sent,
    Map<String, dynamic> stored,
  ) => {
    ..._othersCoreFields,
    if (_isSameTagging(sent[_tagResultField], stored[_tagResultField]) ||
        _isStoredTaggingKept(sent, stored))
      _tagResultField,
    ..._profileLeftToServer(sent, stored),
  };

  /// Whether both hold the result of one and the same tagging. The server
  /// marks a stored result as outdated without a new `generatedAt`, and
  /// writing the result again would lose the mark.
  static bool _isSameTagging(Object? sent, Object? stored) =>
      sent is Map &&
      stored is Map &&
      sent[_generatedAtField] != null &&
      sent[_generatedAtField] == stored[_generatedAtField];

  /// The last guard, for a phone that did not have the server's tagging when it
  /// made its own (BUT-2709): [keptTagResult] over the server's copy.
  static bool _isStoredTaggingKept(
    Map<String, dynamic> sent,
    Map<String, dynamic> stored,
  ) {
    final theirs = _taggingOf(stored);
    final mine = _taggingOf(sent);
    if (theirs == null || mine == null) return false;
    return identical(
      keptTagResult(
        stored: theirs,
        fresh: mine,
        sameRows: isSameFood(sent, stored),
      ),
      theirs,
    );
  }

  /// [sent] with the server's outdated mark, when its tagging was made from
  /// ingredients older than the change that set the mark.
  static Map<String, dynamic> _withMark(
    Map<String, dynamic> sent,
    Map<String, dynamic> stored,
  ) {
    final theirs = _taggingOf(stored);
    final mine = _taggingOf(sent);
    if (theirs?.staleAt == null || mine == null) return sent;
    final kept = keptTagResult(
      stored: theirs,
      fresh: mine,
      sameRows: isSameFood(sent, stored),
    );
    if (identical(kept, mine) || identical(kept, theirs)) return sent;
    return {
      ...sent,
      // The time of the tagging sent, or a repeated send would look like
      // another one.
      _tagResultField: {
        ...kept.toFirestore(),
        _generatedAtField: (sent[_tagResultField] as Map)[_generatedAtField],
      },
    };
  }

  static TagResult? _taggingOf(Map<String, dynamic> core) =>
      switch (core[_tagResultField]) {
        final Map<String, dynamic> result => TagResult.fromFirestore(result),
        _ => null,
      };

  /// What of the choice about the profile a save of [sent] leaves: nothing
  /// when it is newer than [stored]'s (the owner's choice always sets the
  /// time), otherwise all of it. An older one that hides the recipe still
  /// counts, so a phone with a slow clock can take it off, but the later time
  /// stays, or a copy still showing the recipe would count as newer.
  static List<String> _profileLeftToServer(
    Map<String, dynamic> sent,
    Map<String, dynamic> stored,
  ) {
    const all = [_onProfileField, _onProfileAtField];
    final at = sent[_onProfileAtField];
    if (at is! Timestamp) return all;
    final storedAt = stored[_onProfileAtField];
    if (storedAt is! Timestamp || at.compareTo(storedAt) > 0) return const [];
    final hides =
        at != storedAt &&
        sent[_onProfileField] == false &&
        stored[_onProfileField] == true;
    return hides ? const [_onProfileAtField] : all;
  }

  static Map<String, dynamic> _coreOf(Map<String, dynamic> fields) =>
      fields[_coreField] as Map<String, dynamic>;

  /// Writes [recipe] to [ref] if the server is still at [expectedRev], and
  /// returns the revision the server now has. A null [expectedRev] is
  /// written without comparing.
  ///
  /// When the server has moved on but already holds exactly what is sent (a
  /// send repeated after its answer was lost), the save counts as done and
  /// nothing is written (BUT-2162 F3-2: recipes carry no `opId`).
  Future<int> writeAtRevision(
    DocumentReference<Map<String, dynamic>> ref,
    Recipe recipe, {
    int? expectedRev,
  }) {
    return runTransactionWithNativeErrors<int>(firestore, (tx) async {
      final (:server, :data) = await readOwnedRecipe(tx, ref, checkOwner);
      final sent = toFirestore(await _withoutRemoved(tx, ref, recipe, data));
      final serverRev = server.rev ?? 0;
      if (expectedRev != null && serverRev != expectedRev) {
        if (_sameContent(sent, server)) return serverRev;
        throw RecipeRevisionConflictException(server);
      }
      final stored = _coreOf(toFirestore(server));
      final core = _withMark(_coreOf(sent), stored);
      tx.update(ref, {
        ..._contentOf(sent),
        _coreField: _withServerFields(
          core,
          data[_coreField],
          _leftToServer(core, stored),
        ),
        revField: serverRev + 1,
      });
      return serverRev + 1;
    });
  }

  /// Writes [recipe] to [ref] as a new recipe and returns its revision, 0.
  /// When the document already exists (a create sent again after its answer
  /// was lost), nothing is written: the create counts as done while the
  /// server holds the same content at revision 0, and is otherwise a conflict
  /// carrying the server's recipe, so a later save from another device is
  /// neither replaced nor its revision reset.
  Future<int> createOnce(
    DocumentReference<Map<String, dynamic>> ref,
    Recipe recipe,
  ) {
    final fields = toFirestore(recipe);
    return runTransactionWithNativeErrors<int>(firestore, (tx) async {
      final snap = await tx.get(ref);
      final data = snap.data();
      if (!snap.exists || data == null) {
        tx.set(ref, {...fields, ...?recipe.core.origin?.toMap()});
        return 0;
      }
      final server = Recipe.fromMap(snap.id, data);
      await checkOwner(server);
      final sent = toFirestore(await _withoutRemoved(tx, ref, recipe, data));
      if ((server.rev ?? 0) == 0 && _sameContent(sent, server)) return 0;
      throw RecipeRevisionConflictException(server);
    });
  }

  static Future<Recipe> _withoutRemoved(
    Transaction tx,
    DocumentReference<Map<String, dynamic>> ref,
    Recipe recipe,
    Map<String, dynamic> data,
  ) => RemovedRecipeTags.takenOff(
    recipe,
    data,
    ref,
    (tag) async => (await tx.get(tag)).exists,
  );

  /// Both sides through the same serializer, so a difference in how a value
  /// is stored (a Timestamp against a DateTime) is not taken for an edit.
  /// What a content save does not write is not compared. The
  /// removed photos are a request to the server, not content.
  bool _sameContent(Map<String, dynamic> sent, Recipe server) {
    final stored = toFirestore(server);
    final left = _leftToServer(_coreOf(sent), _coreOf(stored));
    return const DeepCollectionEquality().equals(
      _comparable(sent, left)..remove(RecipeSerialization.removedPhotosKey),
      _comparable(stored, left),
    );
  }

  static Map<String, dynamic> _comparable(
    Map<String, dynamic> fields,
    Set<String> left,
  ) => {
    ..._contentOf(fields),
    _coreField: _withServerFields(_coreOf(fields), null, left),
  };

  static Map<String, dynamic> _contentOf(Map<String, dynamic> fields) =>
      {...fields}..removeWhere((key, _) => _sharingFields.contains(key));

  /// [core] with the fields in [left] as [serverCore] holds them; one it lacks
  /// is left out.
  static Map<String, dynamic> _withServerFields(
    Map<String, dynamic> core,
    Object? serverCore,
    Iterable<String> left,
  ) => {
    for (final MapEntry(:key, :value) in core.entries)
      if (!left.contains(key)) key: value,
    if (serverCore is Map)
      for (final key in left)
        if (serverCore.containsKey(key)) key: serverCore[key],
  };
}
