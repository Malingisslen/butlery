import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

enum AccountReader { signOutNotice, winback }

/// The sign-out notice and winback attribution read the same private
/// document at startup. Share one result with the other reader, once.
/// Never use this for authentication, permission or revocation decisions.
final class StartupAccountFields {
  StartupAccountFields._(this.userId, this.signIn, this.reader, this.result)
    : started = clock.now();

  final String userId;
  final DateTime signIn;
  final AccountReader reader;
  final DateTime started;
  final Future<Map<String, dynamic>> result;
  static final _recent = Expando<StartupAccountFields>();
  static const _allowed = [
    'sessionsRevokedAt',
    'lastWinBackVariant',
    'lastWinBackChannel',
    'lastWinBackBucket',
    'lastWinBackSentAt',
  ];

  static Future<Map<String, dynamic>> read({
    required FirebaseFirestore firestore,
    required String userId,
    required DateTime? lastSignIn,
    required AccountReader reader,
    required Future<Map<String, dynamic>?> Function() load,
  }) async {
    final prior = _recent[firestore];
    _recent[firestore] = null;
    if (lastSignIn != null &&
        prior != null &&
        prior.reader != reader &&
        prior.userId == userId &&
        prior.signIn == lastSignIn) {
      final age = clock.now().difference(prior.started);
      if (!age.isNegative && age < const Duration(seconds: 20)) {
        return prior.result;
      }
    }
    final result = load().then(
      (data) => <String, dynamic>{
        if (data != null)
          for (final field in _allowed)
            if (data.containsKey(field)) field: data[field],
      },
    );
    if (lastSignIn == null) return result;
    final entry = StartupAccountFields._(userId, lastSignIn, reader, result);
    _recent[firestore] = entry;
    try {
      return await result;
    } catch (_) {
      if (identical(_recent[firestore], entry)) _recent[firestore] = null;
      rethrow;
    }
  }
}
