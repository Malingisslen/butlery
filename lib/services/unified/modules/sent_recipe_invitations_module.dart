import 'dart:async';

import 'package:rxdart/rxdart.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';

/// Whom the user has invited to their own recipes (BUT-2660), for "Delat med".
///
/// Read once for every recipe, when the first one is asked about, and kept
/// until [stop]: opening the next recipe reads nothing.
class SentRecipeInvitationsModule {
  SentRecipeInvitationsModule({
    required RecipeInvitationsGate gate,
    required InvitedRecipeRepository? Function() repository,
  }) : _gate = gate,
       _repository = repository;

  static const _none = SentRecipeInvitations();

  final RecipeInvitationsGate _gate;
  final InvitedRecipeRepository? Function() _repository;

  StreamSubscription<Map<String, SentRecipeInvitations>>? _subscription;
  BehaviorSubject<Map<String, SentRecipeInvitations>>? _byRecipe;
  String? _userId;

  /// Empty and reads nothing while the gate is off. Says nothing until there
  /// is an answer, and ends with an error when there will be none, so that a
  /// recipe is never shown as unshared because it could not be read. Asking
  /// again after an error tries again.
  Stream<SentRecipeInvitations> forRecipe(String userId, String recipeId) {
    if (_userId != null && _userId != userId) stop();
    final repository = _gate.isOn ? _repository() : null;
    if (repository == null) return Stream.value(_none);
    return (_byRecipe ?? _start(userId, repository)).stream.map(
      (all) => all[recipeId] ?? _none,
    );
  }

  BehaviorSubject<Map<String, SentRecipeInvitations>> _start(
    String userId,
    InvitedRecipeRepository repository,
  ) {
    final byRecipe = BehaviorSubject<Map<String, SentRecipeInvitations>>();
    _userId = userId;
    _byRecipe = byRecipe;
    _subscription = Rx.defer(repository.watchSent).listen(
      byRecipe.add,
      onError: (Object e, StackTrace stackTrace) {
        AppLogger.warning('Sent invitations not read: ${e.runtimeType}');
        byRecipe.addError(e, stackTrace);
        if (identical(byRecipe, _byRecipe)) stop();
      },
    );
    return byRecipe;
  }

  Future<SendRecipeInvitationsResult> send({
    required String recipeId,
    required List<String> userIds,
    required List<RecipeInviteGroup> groups,
    String? message,
  }) {
    if (!_gate.isOn) throw StateError('Recipe invitations are off');
    return _writer().send(
      recipeId: recipeId,
      userIds: userIds,
      groups: groups,
      message: message,
    );
  }

  // Taking back never asks the gate: ending an invitation must always work.

  Future<void> withdraw({required String recipeId, required String userId}) =>
      _writer().withdraw(recipeId: recipeId, userId: userId);

  Future<void> withdrawGroup({
    required String recipeId,
    required String groupId,
  }) => _writer().withdrawGroup(recipeId: recipeId, groupId: groupId);

  InvitedRecipeRepository _writer() {
    final repository = _repository();
    if (repository == null) throw StateError('No invitation repository');
    return repository;
  }

  void stop() {
    unawaited(_subscription?.cancel());
    unawaited(_byRecipe?.close());
    _subscription = null;
    _byRecipe = null;
    _userId = null;
  }
}
