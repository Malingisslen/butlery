import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/notifications/fcm_service/fcm_platform_setup.dart';

/// Which account this phone's push token was handed out for.
///
/// The token belongs to the phone, not to the person: one that outlives a
/// sign-out keeps delivering the old account's notifications to whoever uses
/// the phone next. The owner is written down before a token is asked for and
/// taken away only once Google has deleted the token, so a sign-out without a
/// connection is remembered and finished later.
///
/// Never throws: a sign-in or sign-out cannot fail on it.
class PushTokenOwnership {
  PushTokenOwnership({
    FirebaseMessaging Function()? messaging,
    bool? serverPushSupported,
    this.patience = const Duration(seconds: 5),
  }) : _messaging = messaging ?? (() => FirebaseMessaging.instance),
       _supported = serverPushSupported ?? FcmPlatformSetup.serverPushSupported;

  /// Not cleared at sign-out: outliving it is the point.
  static const String ownerKey = 'push_token_owner_v1';

  /// Not a uid, so every account counts as someone else.
  static const String _nobody = '-';

  /// How long a caller waits for Google before going on without the answer.
  final Duration patience;

  final FirebaseMessaging Function() _messaging;
  final bool _supported;

  /// A deletion still under way. It could take a token minted meanwhile, so
  /// nobody gets one until it is over.
  Future<bool>? _deleting;

  /// Call before asking for a token for [userId]. False: another account's
  /// token could not be deleted, so [userId] must go without push for now.
  Future<bool> claim(String userId) async {
    if (!_supported) return false;
    try {
      if (_deleting != null) await _waitFor(_deleting!);
      if (_deleting != null) return false;
      final prefs = await SharedPreferences.getInstance();
      final owner = prefs.getString(ownerKey);
      if (owner == userId) return true;
      if (owner != null && !await release()) return false;
      await prefs.setString(ownerKey, userId);
      return true;
    } catch (e) {
      AppLogger.warning('PushTokenOwnership: claim failed (${e.runtimeType})');
      return false;
    }
  }

  /// Deletes the token at Google. False when that did not succeed in time;
  /// the owner then stays written down for [settleFor] to try again.
  Future<bool> release() async {
    if (!_supported) return true;
    return _waitFor(_deleting ??= _delete());
  }

  Future<bool> isHeldBy(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(ownerKey) == userId;
    } catch (e) {
      AppLogger.warning('PushTokenOwnership: read failed (${e.runtimeType})');
      return false;
    }
  }

  /// [release] for someone who no longer wants push. The mark is moved to
  /// nobody first, so a deletion that fails is tried again by [settleFor] at
  /// the same person's next start.
  Future<bool> revoke() async {
    if (!_supported) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(ownerKey, _nobody);
    } catch (e) {
      AppLogger.warning('PushTokenOwnership: mark failed (${e.runtimeType})');
    }
    return release();
  }

  /// Deletes a token held for anyone but [userId] (null: nobody signed in).
  /// Costs one local read when there is nothing to do.
  Future<bool> settleFor(String? userId) =>
      _releaseIf((owner) => owner != userId);

  /// Deletes the token only while it is [userId]'s, so work left over from a
  /// sign-out cannot take the next account's.
  Future<bool> releaseFor(String userId) =>
      _releaseIf((owner) => owner == userId);

  Future<bool> _releaseIf(bool Function(String owner) wanted) async {
    if (!_supported) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final owner = prefs.getString(ownerKey);
      if (owner == null || !wanted(owner)) return true;
      return await release();
    } catch (e) {
      AppLogger.warning('PushTokenOwnership: settle failed (${e.runtimeType})');
      return false;
    }
  }

  Future<bool> _waitFor(Future<bool> deleting) =>
      deleting.timeout(patience, onTimeout: () => false);

  Future<bool> _delete() async {
    // So that [_deleting] is set before the `finally` below can clear it.
    await Future<void>.value();
    try {
      // ignore: deprecated_member_use
      await _messaging().deleteToken();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(ownerKey);
      return true;
    } catch (e) {
      AppLogger.warning(
        'PushTokenOwnership: token not deleted, will retry (${e.runtimeType})',
      );
      return false;
    } finally {
      _deleting = null;
    }
  }
}
