import 'dart:async';

import '../infrastructure/mocks/production_mocks.dart';

/// Counts token calls and can hold them open, to stage a phone without a
/// connection.
class PushMessagingFake extends MockFirebaseMessaging {
  int getTokenCalls = 0;
  int deleteTokenCalls = 0;

  /// While set, [getToken] does not answer until it completes.
  Completer<void>? holdGetToken;

  /// While set, [deleteToken] does not answer until it completes.
  Completer<void>? holdDeleteToken;

  bool failDeleteToken = false;

  @override
  Future<String?> getToken({
    String? serviceWorkerScriptPath,
    String? vapidKey,
  }) async {
    getTokenCalls++;
    await holdGetToken?.future;
    return super.getToken();
  }

  @override
  Future<void> deleteToken() async {
    deleteTokenCalls++;
    await holdDeleteToken?.future;
    if (failDeleteToken) throw Exception('offline');
  }
}
