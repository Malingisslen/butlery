import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/persistence/account_pref_keys.dart';

/// Whether this account has answered no when a link import asked if AI may read
/// the page (BUT-2609), so the question is not asked again. A yes is a consent
/// and lives in `ConsentService`; a missing consent alone does not tell a no
/// from a question never put. Device only; never throws.
class AiReadingNoStore {
  const AiReadingNoStore({required String? Function() currentUserId})
    : _currentUserId = currentUserId;

  final String? Function() _currentUserId;

  String? get _key => AccountPrefKeys.forAccount(
    AccountPrefKeys.aiReadingNo,
    _currentUserId(),
  );

  Future<bool> saidNo() async {
    try {
      final key = _key;
      if (key == null) return false;
      return (await SharedPreferences.getInstance()).getBool(key) ?? false;
    } catch (e) {
      AppLogger.warning('AiReadingNoStore: read failed (${e.runtimeType})');
      return false;
    }
  }

  Future<void> saveNo() async {
    try {
      final key = _key;
      if (key == null) return;
      await (await SharedPreferences.getInstance()).setBool(key, true);
    } catch (e) {
      AppLogger.warning('AiReadingNoStore: write failed (${e.runtimeType})');
    }
  }
}
