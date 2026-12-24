import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:rxdart/rxdart.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/received_recipe_invitation.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/friends/incoming_invitations.dart';
import 'package:butlery/repositories/firebase/invited_mine_write.dart';
import 'package:butlery/repositories/firebase/invited_recipe_mapper.dart';
import 'package:butlery/repositories/firebase/modules/recipe_tag_operations.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/firebase/sent_recipe_invitations_mapper.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';

/// Reads the signed-in user's own `users/{uid}/invited_recipes`, never another
/// person's. The server alone makes, updates and removes a copy; from here
/// only `mine` is written ([InvitedMineWrite]).
///
/// The gate stops reading, sending and accepting. Declining, withdrawing and
/// leaving never ask it: getting out of something must always work.
class FirebaseInvitedRecipeRepository extends BaseFirebaseRepository<Recipe>
    with UserScopedFirebaseRepository<Recipe>
    implements InvitedRecipeRepository {
  FirebaseInvitedRecipeRepository({
    super.firestore,
    required super.authRepository,
    required RecipeInvitationsGate gate,
    required IncomingInvitations incoming,
    super.auditRepository,
    super.timestampProvider,
    FirebaseFunctions? functions,
  }) : _gate = gate,
       _incoming = incoming,
       _injectedFunctions = functions;

  /// Mirrors MAX_INVITED_RECIPES_PER_PERSON in
  /// functions/src/recipes/recipe-invitation-store.ts.
  static const int maxCopies = 100;

  final RecipeInvitationsGate _gate;
  final IncomingInvitations _incoming;
  final FirebaseFunctions? _injectedFunctions;

  // Resolved lazily so constructing the repository never needs a Firebase app.
  late final FirebaseFunctions _functions =
      _injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1');

  @override
  String get collectionName => FirestoreCollections.invitedRecipes;

  @override
  Recipe fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final recipe = invitedRecipeFrom(doc.id, doc.data() ?? const {});
    if (recipe == null) {
      throw const FormatException('Not a readable invited recipe');
    }
    return recipe;
  }

  /// Refused below before it gets here; the owner's content is never written.
  @override
  Map<String, dynamic> toFirestore(Recipe entity) =>
      throw UnsupportedError('An invited recipe is not written whole');

  @override
  String getId(Recipe entity) => (entity.invitation?.copyId).orEmpty();

  @override
  Future<bool> validateCreatePermission(String userId, Recipe entity) async =>
      false;

  /// Every read goes to the user's own collection ([getCollectionRef]).
  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    Recipe? entity,
  ) async => userId == currentUserId && entity?.invitation != null;

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    Recipe entity,
  ) async => false;

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => false;

  @override
  Stream<List<Recipe>> watchActive() {
    if (!_gate.isOn) return Stream.value(const []);
    return getCollectionRef()
        .where('state', isEqualTo: 'active')
        .limit(maxCopies)
        .snapshots()
        .map((snapshot) {
          // Switched off while listening: hidden at the next change.
          if (!_gate.isOn) return const <Recipe>[];
          return [
            for (final doc in snapshot.docs)
              ?invitedRecipeFrom(doc.id, doc.data()),
          ]..sort(_newestYesFirst);
        });
  }

  static int _newestYesFirst(Recipe a, Recipe b) {
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    return (b.invitation?.acceptedAt ?? epoch).compareTo(
      a.invitation?.acceptedAt ?? epoch,
    );
  }

  @override
  Stream<List<ReceivedRecipeInvitation>> watchReceived() {
    if (!_gate.isOn) return Stream.value(const []);
    return _incoming
        .watch(requireCurrentUserId(), SocialRequestType.recipeInvitation)
        .map(
          (rows) => [
            if (_gate.isOn)
              for (final row in rows)
                ?ReceivedRecipeInvitation.fromRequest(row),
          ],
        );
  }

  /// No limit on either query: a recipe that was cut off would look as if
  /// nobody had access to it.
  @override
  Stream<Map<String, SentRecipeInvitations>> watchSent() {
    if (!_gate.isOn) return Stream.value(const {});
    final uid = requireCurrentUserId();
    return Rx.combineLatest2(
      firestore
          .collection(FirestoreCollections.recipeInviteMembers)
          .where('ownerId', isEqualTo: uid)
          .snapshots(),
      // The rules let a sender read only rows with their own `fromUserId`, and
      // the server leaves it out on a group's: no name can come back from one.
      firestore
          .collection(FirestoreCollections.socialRequests)
          .where('fromUserId', isEqualTo: uid)
          .where('type', isEqualTo: SocialRequestType.recipeInvitation.name)
          .where('status', isEqualTo: SocialRequestStatus.pending.name)
          .snapshots(),
      (members, named) => _gate.isOn
          ? sentRecipeInvitationsFrom(
              members: members.docs.map((doc) => doc.data()),
              named: named.docs.map(
                (doc) => SocialRequest.fromMap(doc.id, doc.data()),
              ),
            )
          : const {},
    );
  }

  @override
  Future<SendRecipeInvitationsResult> send({
    required String recipeId,
    List<String> userIds = const [],
    List<RecipeInviteGroup> groups = const [],
    String? message,
  }) async {
    _requireOn();
    final answer = await _call(
      'sendRecipeInvitations',
      _recipients(recipeId, userIds, groups, message),
    );
    final sent = (answer['sent'] as List?) ?? const [];
    final skipped = (answer['skipped'] as List?) ?? const [];
    final counts = (answer['groups'] as List?) ?? const [];
    return SendRecipeInvitationsResult(
      sent: {
        for (final entry in sent.cast<Map>())
          entry['userId'] as String: entry['invitationId'] as String,
      },
      skipped: [
        for (final entry in skipped.cast<Map>())
          RecipeInviteSkip(
            entry['userId'] as String,
            _skipReasonOf(entry['reason']),
          ),
      ],
      groups: {
        for (final entry in counts.cast<Map>())
          entry['groupId'] as String: RecipeInviteGroupCount(
            sent: (entry['sent'] as num).toInt(),
            full: (entry['full'] as num).toInt(),
          ),
      },
    );
  }

  @override
  Future<RecipeCopiesResult> shareCopies({
    required String recipeId,
    List<String> userIds = const [],
    List<RecipeInviteGroup> groups = const [],
    String? message,
  }) async {
    _requireOn();
    final answer = await _call(
      'shareRecipeCopies',
      _recipients(recipeId, userIds, groups, message),
      timeout: _copiesTimeout,
    );
    return RecipeCopiesResult(
      people: (answer['people'] as num).toInt(),
      groups: {
        for (final entry
            in ((answer['groups'] as List?) ?? const []).cast<Map>())
          entry['groupId'] as String: (entry['reached'] as num).toInt(),
      },
    );
  }

  /// The server's own limit (`share-recipe-copies.ts`): one call may write
  /// hundreds of copies, and giving up earlier would call a sent copy failed.
  static const _copiesTimeout = Duration(seconds: 300);

  static Map<String, dynamic> _recipients(
    String recipeId,
    List<String> userIds,
    List<RecipeInviteGroup> groups,
    String? message,
  ) => {
    'recipeId': recipeId,
    'userIds': userIds,
    if (groups.isNotEmpty)
      'groups': [
        for (final group in groups)
          {'ownerId': group.ownerId, 'groupId': group.groupId},
      ],
    'message': ?message,
  };

  static RecipeInviteSkipReason _skipReasonOf(Object? raw) => switch (raw) {
    'self' => RecipeInviteSkipReason.self,
    'already_member' => RecipeInviteSkipReason.alreadyMember,
    'already_invited' => RecipeInviteSkipReason.alreadyInvited,
    'full' => RecipeInviteSkipReason.full,
    _ => RecipeInviteSkipReason.unavailable,
  };

  @override
  Future<AcceptedRecipeInvitation> accept(String invitationId) async {
    _requireOn();
    final answer = await _call('acceptRecipeInvitation', {
      'invitationId': invitationId,
    });
    return AcceptedRecipeInvitation(
      copyId: answer['copyId'] as String,
      ownerId: answer['ownerId'] as String,
      recipeId: answer['recipeId'] as String,
    );
  }

  @override
  Future<void> withdraw({
    required String recipeId,
    required String userId,
  }) => _call('endRecipeInvitation', {'recipeId': recipeId, 'userId': userId});

  @override
  Future<void> withdrawGroup({
    required String recipeId,
    required String groupId,
  }) =>
      _call('endRecipeInvitation', {'recipeId': recipeId, 'groupId': groupId});

  @override
  Future<void> leave({
    required String recipeId,
    required String ownerId,
  }) =>
      _call('endRecipeInvitation', {'recipeId': recipeId, 'ownerId': ownerId});

  @override
  Future<void> decline(String invitationId) async {
    final uid = requireCurrentUserId();
    final ref = firestore
        .collection(FirestoreCollections.socialRequests)
        .doc(invitationId);
    try {
      // From the server: offline, the write would queue and report a no that
      // nobody has seen.
      final doc = await ref.get(const GetOptions(source: Source.server));
      final row = SocialRequest.fromMap(doc.id, doc.data() ?? const {});
      final mine =
          doc.exists &&
          row.isRecipeInvitation &&
          row.isPending &&
          row.toUserId == uid;
      logPermissionCheck(
        userId: uid,
        resource: 'recipe_invitation/$invitationId',
        operation: 'decline',
        granted: mine,
      );
      if (!mine) throw _unavailable(invitationId);
      await ref.update({
        'status': SocialRequestStatus.rejected.name,
        'respondedAt': timestampProvider.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      if (!_isGone(e)) rethrow;
      throw _unavailable(invitationId);
    }
  }

  @override
  Future<void> setFavorite(String copyId, {required bool isFavorite}) =>
      _writeMine(copyId, InvitedMineWrite.favorite(isFavorite: isFavorite));

  @override
  Future<void> setPersonalTags(
    String copyId,
    List<RecipePersonalTag> tags,
  ) async => _writeMine(copyId, InvitedMineWrite.personalTags(tags));

  late final RecipeTagOperations _tags = RecipeTagOperations(
    firestore: firestore,
    getCollectionForUser: getCollectionForUser,
    field: 'mine',
  );

  @override
  Future<int> renamePersonalTag(String tagId, String newName) async =>
      _gate.isOn
      ? _tags.renamePersonalTagInRecipes(currentUserId, tagId, newName)
      : 0;

  @override
  Future<int> removePersonalTag(String tagId) async =>
      _gate.isOn ? _tags.removePersonalTagFromRecipes(currentUserId, tagId) : 0;

  @override
  Future<int> replacePersonalTag(
    String fromTagId,
    String toTagId,
    Map<String, dynamic> toTagRichEntry,
  ) async => _gate.isOn
      ? _tags.replaceTagInRecipes(
          currentUserId,
          fromTagId,
          toTagId,
          toTagRichEntry,
        )
      : 0;

  Future<void> _writeMine(String copyId, Map<String, Object?> fields) async {
    try {
      await awaitOrLeaveQueued(
        getCollectionRef().doc(copyId).update(fields),
        what: 'own part of an invited recipe',
      );
    } on FirebaseException catch (e) {
      if (!_isGone(e)) rethrow;
      throw _unavailable(copyId);
    }
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> input, {
    Duration? timeout,
  }) async {
    requireCurrentUserId();
    final result = await _functions
        .httpsCallable(
          name,
          options: timeout == null
              ? null
              : HttpsCallableOptions(timeout: timeout),
        )
        .call<Map<String, dynamic>>(input);
    return result.data;
  }

  void _requireOn() {
    if (!_gate.isOn) throw _unavailable(null);
  }

  /// A rule reads the stored document, so what no longer exists is refused
  /// rather than answered as missing.
  static bool _isGone(FirebaseException e) =>
      e.code == 'permission-denied' || e.code == 'not-found';

  static ResourceNotFoundException _unavailable(String? id) =>
      ResourceNotFoundException(
        'Recipe invitation is not available',
        resourceType: 'recipe_invitation',
        resourceId: id,
      );
}
