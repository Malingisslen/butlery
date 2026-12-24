import 'dart:async';

import 'package:firebase_core/firebase_core.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/received_recipe_invitation.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

enum RecipeInvitationOutcome {
  accepted,
  declined,
  offline,
  notAvailable,
  failed,
}

/// The recipe invitations that wait for the user's answer (BUT-2660), and
/// answering one. Built only while recipe invitations are on.
class RecipeInvitationsViewModel extends BaseViewModel {
  RecipeInvitationsViewModel({
    required InvitedRecipeRepository repository,
    required UnifiedRecipeService recipes,
  }) : _repository = repository,
       _recipes = recipes {
    try {
      _subscription = _repository.watchReceived().listen(
        _take,
        onError: _onError,
      );
    } catch (e) {
      _onError(e);
    }
  }

  /// Null when the services are not there.
  static RecipeInvitationsViewModel? fromServices() {
    final repository = ServiceLocator.tryGet<InvitedRecipeRepository>();
    final recipes = ServiceLocator.tryGet<UnifiedRecipeService>();
    return repository == null || recipes == null
        ? null
        : RecipeInvitationsViewModel(repository: repository, recipes: recipes);
  }

  final InvitedRecipeRepository _repository;
  final UnifiedRecipeService _recipes;
  StreamSubscription<List<ReceivedRecipeInvitation>>? _subscription;

  List<ReceivedRecipeInvitation> _received = const [];

  /// The ones being answered. A card stays while its yes is on the way, also
  /// after the server no longer lists it as waiting, until the recipe is here.
  final Map<String, ReceivedRecipeInvitation> _answering = {};

  /// Answered or void, whatever the next snapshot still says.
  final Set<String> _done = {};

  List<ReceivedRecipeInvitation> get invitations {
    final listed = {for (final i in _received) i.id};
    return [
      for (final i in _answering.values)
        if (!listed.contains(i.id)) i,
      for (final i in _received)
        if (!_done.contains(i.id) && !i.isExpired) i,
    ];
  }

  bool isAnswering(String id) => _answering.containsKey(id);

  void _take(List<ReceivedRecipeInvitation> rows) {
    if (isDisposed) return;
    _received = rows;
    notifyListeners();
  }

  /// The cards are extra on the views that show them: a failed read leaves
  /// them out and no more.
  void _onError(Object e) {
    AppLogger.warning('Recipe invitations not read: ${e.runtimeType}');
  }

  Future<RecipeInvitationOutcome> accept(ReceivedRecipeInvitation invitation) =>
      _answer(invitation, () async {
        final accepted = await _repository.accept(invitation.id);
        await _recipes.awaitInvitedRecipe(accepted.recipeId);
        return RecipeInvitationOutcome.accepted;
      });

  Future<RecipeInvitationOutcome> decline(
    ReceivedRecipeInvitation invitation,
  ) => _answer(invitation, () async {
    await _repository.decline(invitation.id);
    return RecipeInvitationOutcome.declined;
  });

  /// Hides every invitation from [ownerId] after they were blocked.
  void dismissFrom(String ownerId) {
    _done.addAll(_received.where((i) => i.ownerId == ownerId).map((i) => i.id));
    if (!isDisposed) notifyListeners();
  }

  Future<RecipeInvitationOutcome> _answer(
    ReceivedRecipeInvitation invitation,
    Future<RecipeInvitationOutcome> Function() call,
  ) async {
    if (isAnswering(invitation.id)) return RecipeInvitationOutcome.failed;
    _answering[invitation.id] = invitation;
    notifyListeners();
    var outcome = RecipeInvitationOutcome.failed;
    try {
      outcome = await call();
    } on ResourceNotFoundException {
      outcome = RecipeInvitationOutcome.notAvailable;
    } on FirebaseException catch (e) {
      outcome = switch (e.code) {
        'unavailable' => RecipeInvitationOutcome.offline,
        'failed-precondition' ||
        'not-found' ||
        'permission-denied' => RecipeInvitationOutcome.notAvailable,
        _ => RecipeInvitationOutcome.failed,
      };
    } catch (e) {
      AppLogger.warning('Recipe invitation not answered: ${e.runtimeType}');
    } finally {
      // Offline and failed leave the card for another try.
      if (outcome != RecipeInvitationOutcome.offline &&
          outcome != RecipeInvitationOutcome.failed) {
        _done.add(invitation.id);
      }
      _answering.remove(invitation.id);
      if (!isDisposed) notifyListeners();
    }
    return outcome;
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
