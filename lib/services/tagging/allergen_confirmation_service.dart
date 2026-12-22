import 'dart:async';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/allergen_confirmation_repository.dart';
import 'package:butlery/services/tagging/correction_trust.dart';

/// Keeps [CorrectionTrust] in step with who is signed in and what they have
/// confirmed (BUT-2607). Until the confirmations are read, none counts.
class AllergenConfirmationService extends BaseService
    implements CorrectionReader {
  AllergenConfirmationService({
    required AllergenConfirmationRepository repository,
    required String? Function() currentUserId,
    required Stream<String?> accountChanges,
  }) : _repository = repository,
       _currentUserId = currentUserId,
       _accountChanges = accountChanges;

  final AllergenConfirmationRepository _repository;
  final String? Function() _currentUserId;
  final Stream<String?> _accountChanges;

  StreamSubscription<String?>? _accountSub;
  StreamSubscription<AllergenConfirmations>? _confirmationsSub;

  /// Whose confirmations [_confirmed] holds.
  String? _confirmedBy;
  AllergenConfirmations _confirmed = const {};

  @override
  String get serviceName => 'AllergenConfirmationService';

  @override
  String? get viewerId => _currentUserId();

  @override
  String? confirmedFingerprint(String recipeId, String allergenKey) {
    if (_confirmedBy == null || _confirmedBy != viewerId) return null;
    final keys = _confirmed[recipeId];
    return keys == null ? null : keys[allergenKey];
  }

  @override
  Future<void> onInitialize() async {
    CorrectionTrust.readAs(this);
    _follow(viewerId);
    _accountSub = _accountChanges.listen(_follow);
  }

  /// Stores the signed-in user's yes to the correction of [allergenKey] on
  /// [recipe] as it stands now, or takes it back. False when that failed.
  Future<bool> setConfirmed(
    Recipe recipe,
    String allergenKey, {
    required bool confirmed,
  }) async {
    final userId = viewerId;
    if (userId == null) return false;
    return await executeServiceOperation<bool>(
          () async {
            await _repository.set(
              userId: userId,
              recipeId: recipe.id,
              allergenKey: allergenKey,
              fingerprint: confirmed
                  ? CorrectionTrust.fingerprint(recipe, allergenKey)
                  : null,
            );
            return true;
          },
          operationName: 'setConfirmed',
          defaultValue: false,
        ) ??
        false;
  }

  void _follow(String? userId) {
    if (userId == _confirmedBy && _confirmationsSub != null) return;
    unawaited(_confirmationsSub?.cancel());
    _confirmationsSub = null;
    _confirmedBy = userId;
    _confirmed = const {};
    CorrectionTrust.notifyChanged();
    if (userId == null) return;
    _confirmationsSub = _repository
        .watch(userId)
        .listen(
          (confirmed) {
            if (_confirmedBy != userId) return;
            _confirmed = confirmed;
            CorrectionTrust.notifyChanged();
          },
          onError: (Object e) {
            AppLogger.warning(
              'Allergen confirmations not read (${e.runtimeType})',
            );
            if (_confirmedBy != userId) return;
            // An error ends the stream; the next account event reads again.
            _confirmationsSub = null;
            _confirmed = const {};
            CorrectionTrust.notifyChanged();
          },
        );
  }

  @override
  Future<void> onDispose() async {
    await _accountSub?.cancel();
    await _confirmationsSub?.cancel();
    CorrectionTrust.readAs(null);
  }
}
