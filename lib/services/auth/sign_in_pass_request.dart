import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/utils/logger.dart';

/// Asks for the single-use pass that lets a password re-check through while
/// the address is unverified (BUT-2590).
///
/// Never throws: the guest list decides.
Future<void> requestSignInPass(FirebaseFunctions functions) async {
  try {
    await functions
        .httpsCallable(
          'issueSignInPass',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 10)),
        )
        .call<dynamic>();
  } on FirebaseFunctionsException catch (e) {
    AppLogger.warning('Sign-in pass not issued: ${e.code}');
  } catch (e) {
    AppLogger.warning('Sign-in pass not issued: ${e.runtimeType}');
  }
}
