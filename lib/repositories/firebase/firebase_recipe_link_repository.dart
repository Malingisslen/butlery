import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/recipe/own_recipe_link.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_link_repository.dart';
import 'package:butlery/repositories/mixins/permission_validation_mixin.dart';

/// Not a [BaseFirebaseRepository]: `firestore.rules` refuses every client write
/// to `users/{uid}/recipe_links`, so its CRUD would have no caller.
///
/// No log line here holds a code or an address: who opened which link is kept
/// nowhere.
class FirebaseRecipeLinkRepository
    with PermissionValidationMixin
    implements RecipeLinkRepository {
  FirebaseRecipeLinkRepository({
    required FirebaseFirestore firestore,
    required AuthRepository authRepository,
    FirebaseFunctions? functions,
  }) : _firestore = firestore,
       _authRepository = authRepository,
       _injectedFunctions = functions;

  static const String _codeField = 'code';

  /// The server's one message for every link that shows nothing. A function
  /// that is not deployed answers `not-found` too, with other words.
  static const String _goneMessage = 'recipe-link-gone';

  /// `LinkRefusal` in `functions/src/recipes/recipe-link-store.ts`, the message
  /// of a `failed-precondition`.
  static const Map<String, OwnRecipeLinkFailure> refusals = {
    'recipe-links-off': OwnRecipeLinkFailure.linksOff,
    'recipe-gone': OwnRecipeLinkFailure.recipeGone,
    'recipe-shared': OwnRecipeLinkFailure.recipeShared,
    'account-gone': OwnRecipeLinkFailure.accountGone,
    'link-blocked': OwnRecipeLinkFailure.linkBlocked,
    'coarse-words': OwnRecipeLinkFailure.coarseWords,
  };

  /// The messages of a `permission-denied` in
  /// `functions/src/shared/caller-eligibility.ts` that the user can act on.
  static const Map<String, OwnRecipeLinkFailure> accountRefusals = {
    'guest-not-allowed': OwnRecipeLinkFailure.guest,
    'New accounts must verify their email or wait before using this.':
        OwnRecipeLinkFailure.accountTooNew,
  };

  static const Set<String> _offlineCodes = {'unavailable', 'deadline-exceeded'};

  static const _signedOut = OwnRecipeLinkException(
    OwnRecipeLinkFailure.signedOut,
  );

  final FirebaseFirestore _firestore;
  final AuthRepository _authRepository;
  final FirebaseFunctions? _injectedFunctions;

  late final FirebaseFunctions _functions =
      _injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1');

  String _signedInUser(
    String operation, {
    Exception refusal = const LinkedRecipeException(
      LinkedRecipeFailure.signedOut,
    ),
  }) {
    final userId = _authRepository.currentUserId;
    if (userId == null || userId.isEmpty) {
      logPermissionCheck(
        userId: 'anonymous',
        resource: FirestoreCollections.userRecipeLinks,
        operation: operation,
        granted: false,
        details: 'not signed in',
      );
      throw refusal;
    }
    return userId;
  }

  @override
  Future<String?> ownRecipeIdFor(String code) async {
    final userId = _signedInUser('read_own_recipe_link');
    final rows = await _firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userRecipeLinks)
        .where(_codeField, isEqualTo: code)
        .limit(1)
        .get();
    return rows.docs.firstOrNull?.id;
  }

  @override
  Future<LinkedRecipe> readLinkedRecipe(String code) async {
    _signedInUser('read_linked_recipe');
    try {
      final data = await _call('getLinkedRecipe', {_codeField: code});
      if (data is! Map) throw const FormatException('linked recipe: answer');
      return LinkedRecipe.fromAnswer(data);
    } on FirebaseFunctionsException catch (e) {
      final failure = failureFor(e);
      if (failure != LinkedRecipeFailure.gone) {
        AppLogger.warning('Linked recipe not read: ${e.code}');
      }
      throw LinkedRecipeException(failure);
    } on FormatException catch (e) {
      AppLogger.warning('Linked recipe not readable: ${e.message}');
      throw const LinkedRecipeException(LinkedRecipeFailure.other);
    }
  }

  @override
  Future<OwnRecipeLink?> readOwnLink(String recipeId) async {
    final userId = _signedInUser('read_own_recipe_link', refusal: _signedOut);
    try {
      final row = await _firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreCollections.userRecipeLinks)
          .doc(recipeId)
          .get(const GetOptions(source: Source.server));
      final data = row.data();
      return data == null ? null : OwnRecipeLink.fromRow(data);
    } on FirebaseException catch (e) {
      AppLogger.warning('Own recipe link not read: ${e.code}');
      throw OwnRecipeLinkException(
        _offlineCodes.contains(e.code)
            ? OwnRecipeLinkFailure.offline
            : OwnRecipeLinkFailure.other,
      );
    }
  }

  @override
  Future<OpenedRecipeLink> createRecipeLink(
    String recipeId, {
    String? reopenCode,
  }) => _changeOwnLink(
    'createRecipeLink',
    {'recipeId': recipeId, 'reopenCode': ?reopenCode},
    OpenedRecipeLink.fromAnswer,
  );

  @override
  Future<bool> closeRecipeLink(String recipeId) =>
      _changeOwnLink('closeRecipeLink', {'recipeId': recipeId}, (answer) {
        final closed = answer is Map ? answer['closed'] : null;
        if (closed is! bool) throw const FormatException('recipe link: closed');
        return closed;
      });

  Future<T> _changeOwnLink<T>(
    String function,
    Map<String, dynamic> data,
    T Function(Object? answer) read,
  ) async {
    _signedInUser(function, refusal: _signedOut);
    try {
      return read(await _call(function, data));
    } on FirebaseFunctionsException catch (e) {
      final failure = ownLinkFailureFor(e);
      AppLogger.warning('$function refused: ${e.code} ${failure.name}');
      throw OwnRecipeLinkException(failure);
    } on FormatException catch (e) {
      AppLogger.warning('$function answer not readable: ${e.message}');
      throw const OwnRecipeLinkException(OwnRecipeLinkFailure.other);
    }
  }

  Future<Object?> _call(String function, Map<String, dynamic> data) async {
    final result = await _functions
        .httpsCallable(
          function,
          options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
        )
        .call<Object?>(data);
    return result.data;
  }

  static OwnRecipeLinkFailure ownLinkFailureFor(FirebaseFunctionsException e) =>
      switch (e.code) {
        'failed-precondition' =>
          refusals[e.message] ?? OwnRecipeLinkFailure.other,
        'permission-denied' =>
          accountRefusals[e.message] ?? OwnRecipeLinkFailure.notAllowed,
        'resource-exhausted' => OwnRecipeLinkFailure.rateLimited,
        final code when _offlineCodes.contains(code) =>
          OwnRecipeLinkFailure.offline,
        _ => OwnRecipeLinkFailure.other,
      };

  static LinkedRecipeFailure failureFor(FirebaseFunctionsException e) =>
      switch (e.code) {
        'not-found' when e.message == _goneMessage => LinkedRecipeFailure.gone,
        'resource-exhausted' => LinkedRecipeFailure.rateLimited,
        final code when _offlineCodes.contains(code) =>
          LinkedRecipeFailure.offline,
        // `unauthenticated` with someone signed in is a refused App Check
        // token, which signing in again does not mend.
        _ => LinkedRecipeFailure.other,
      };
}
