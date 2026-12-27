import 'dart:async';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/own_recipe_link.dart';
import 'package:butlery/repositories/interfaces/recipe_link_repository.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';

/// The open link to one of the user's own recipes (BUT-681): whether there is
/// one, turning it on and turning it off.
///
/// Every method throws an [OwnRecipeLinkException] and nothing else.
class OwnRecipeLinkService extends BaseService {
  OwnRecipeLinkService({
    required RecipeLinkRepository repository,
    required RecipeLinksGate gate,
    required bool Function() isOnline,
    this.readBudget = const Duration(seconds: 5),
  }) : _repository = repository,
       _gate = gate,
       _isOnline = isOnline;

  final RecipeLinkRepository _repository;
  final RecipeLinksGate _gate;
  final bool Function() _isOnline;

  /// How long the sheet may wait to learn whether the recipe has a link.
  final Duration readBudget;

  @override
  String get serviceName => 'OwnRecipeLinkService';

  /// The link [recipeId] has, or null when it has none. A failure is not "no
  /// link": there may be one that is open.
  Future<OwnRecipeLink?> read(String recipeId) =>
      _guard(() => _repository.readOwnLink(recipeId).timeout(readBudget));

  /// Opens the link to [recipeId], or hands out the one that is open. For
  /// Ångra, [reopenCode] is the code the link had when it was closed.
  Future<OpenedRecipeLink> open(String recipeId, {String? reopenCode}) =>
      _guard(() {
        if (!_gate.isOn) {
          throw const OwnRecipeLinkException(OwnRecipeLinkFailure.linksOff);
        }
        return _repository.createRecipeLink(recipeId, reopenCode: reopenCode);
      });

  /// Closes the link to [recipeId]. False when none was open, so the link is
  /// off either way. Never asks the gate: taking a link back always works.
  Future<bool> close(String recipeId) =>
      _guard(() => _repository.closeRecipeLink(recipeId));

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on OwnRecipeLinkException catch (e) {
      // Android reports a call that never left the phone as `internal`.
      if (e.failure == OwnRecipeLinkFailure.other && !_isOnline()) {
        throw const OwnRecipeLinkException(OwnRecipeLinkFailure.offline);
      }
      rethrow;
    } on TimeoutException {
      throw const OwnRecipeLinkException(OwnRecipeLinkFailure.offline);
    } catch (e) {
      AppLogger.warning('$serviceName: ${e.runtimeType}');
      throw OwnRecipeLinkException(
        _isOnline() ? OwnRecipeLinkFailure.other : OwnRecipeLinkFailure.offline,
      );
    }
  }
}
