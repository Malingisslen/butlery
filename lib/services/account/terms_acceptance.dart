import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/user_service.dart';

/// BUT-1400: records that [uid] accepted the current terms, at the moment the
/// account is made: a sign-up, a guest start or a guest becoming an account
/// (BUT-920). Best-effort: a failure is logged and swallowed, because this
/// record must never block a sign-up.
Future<void> recordTermsAcceptance(
  UserRepository repository,
  String uid,
) async {
  try {
    await repository.recordTermsAcceptance(
      uid,
      UserService.currentTermsVersion,
    );
  } catch (e) {
    AppLogger.warning('⚠️ Kunde inte registrera villkorsgodkännande: $e');
  }
}

/// Records that [uid] accepted the current terms in the start-up question
/// (BUT-2681). Unlike [recordTermsAcceptance] a failure is thrown, so the
/// question can say that nothing was saved. Without a connection the write
/// stays in Firestore's queue.
Future<void> acceptCurrentTerms(UserRepository repository, String uid) =>
    awaitOrLeaveQueued(
      repository.recordTermsAcceptance(uid, UserService.currentTermsVersion),
      what: 'terms acceptance',
    );

/// Whether an acceptance of [version] covers the terms this app knows. A newer
/// version does: an app not yet updated must not ask again, since the answer
/// would put its older version over the newer acceptance.
bool isCurrentTermsVersion(String? version) =>
    version != null &&
    compareConsentVersions(version, UserService.currentTermsVersion) >= 0;
