import 'dart:async' show unawaited;

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/family/own_allergen_share_mirror.dart';
import 'package:butlery/services/user_service/own_profile_port.dart';

/// The user's own allergen and diet list for [UserService]: saving it with the
/// household shares that carry it, and withdrawing the consent behind it
/// (BUT-2569).
class OwnAllergenSettingsWriter {
  OwnAllergenSettingsWriter({
    required OwnProfilePort port,
    required UserRepository repository,
    required OwnAllergenShareMirror shareMirror,
  }) : _port = port,
       _repository = repository,
       _shareMirror = shareMirror;

  final OwnProfilePort _port;
  final UserRepository _repository;
  final OwnAllergenShareMirror _shareMirror;
  Future<void> _lastWrite = Future.value();

  /// Update user's allergen preferences.
  Future<bool> update(UserAllergenPreferences preferences) {
    final replaces =
        _port.profile?.allergenPreferences ?? UserAllergenPreferences.none;
    return _write(preferences, (userId) async {
      final sharedCopies = await _shareMirror.sharesFor(userId, preferences);
      await _repository.updateAllergenPreferences(
        userId,
        preferences,
        replaces: replaces,
        sharedCopies: sharedCopies,
      );
    });
  }

  /// Withdraws the consent: the lists and the record go, and so does every
  /// household share. The shares go first. An emptied share would tell the
  /// household "no allergies", while a missing one gives it the
  /// common-allergen floor, and a failure after it leaves the own list in
  /// place, so repeating the call finishes the job.
  Future<bool> withdraw() {
    final cleared =
        (_port.profile?.allergenPreferences ?? UserAllergenPreferences.none)
            .withoutChoices();
    return _write(cleared, (userId) async {
      await _shareMirror.revokeAll();
      await _repository.updateAllergenPreferences(
        userId,
        cleared,
        replaces: null,
      );
    });
  }

  /// One write at a time, in the order asked for: each replaces the whole
  /// list, so two quick ticks landing in the other order would drop an
  /// allergen.
  Future<bool> _write(
    UserAllergenPreferences after,
    Future<void> Function(String userId) write,
  ) {
    final askedBy = _port.userId;
    final run = _lastWrite.then((_) => _writeNow(askedBy, after, write));
    _lastWrite = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<bool> _writeNow(
    String? askedBy,
    UserAllergenPreferences after,
    Future<void> Function(String userId) write,
  ) async {
    final userId = _port.userId;
    final profile = _port.profile;
    if (userId == null || userId != askedBy || profile == null) {
      AppLogger.warning(
        '⚠️ Cannot update allergen preferences - no current user',
      );
      return false;
    }
    // The write replaces both lists, and what the screen shows was built from
    // the profile. Without a settings read that is "nothing chosen", which
    // would erase real allergies (BUT-1663).
    if (!profile.settingsMerged || profile.uid != userId) {
      AppLogger.warning(
        '⚠️ Cannot update allergen preferences - settings were not read',
      );
      _port.setError(AppLocale.current.errorCouldNotUpdateAllergenSettings);
      return false;
    }

    try {
      _port.setLoading(true);
      _port.clearError();
      AppLogger.info(
        '🍽️ Updating allergen preferences for user: ${userId.maskedUserId}',
      );
      await write(userId);
      _show(userId, after);

      final before = profile.allergenPreferences;
      final hadConsent = before?.hasOwnConsent ?? false;
      if (hadConsent != after.hasOwnConsent) {
        // Not awaited: the save is done, and a lost connection would hold the
        // screen on the audit row.
        unawaited(
          _repository.logOwnAllergenConsent(
            userId,
            granted: after.hasOwnConsent,
            version: after.consentVersion ?? before?.consentVersion,
          ),
        );
      }

      AppLogger.success('✅ Allergen preferences updated successfully');
      return true;
    } on AllergenConsentChangedException catch (e) {
      AppLogger.warning(
        '⚠️ Allergen consent changed on another device - showing the stored list',
      );
      _show(userId, e.stored);
      _port.setError(AppLocale.current.errorCouldNotUpdateAllergenSettings);
      return false;
    } catch (e) {
      AppLogger.error('❌ Failed to update allergen preferences', e);
      _port.setError(AppLocale.current.errorCouldNotUpdateAllergenSettings);
      return false;
    } finally {
      _port.setLoading(false);
    }
  }

  void _show(String userId, UserAllergenPreferences list) {
    // The awaits before this may have seen a sign-out replace the profile.
    final current = _port.profile;
    if (current != null && current.uid == userId) {
      final updated = current.copyWith(allergenPreferences: list);
      _port.profile = updated;
      _port.cacheProfile(userId, updated);
    }
    _port.notifyListeners();
  }
}
