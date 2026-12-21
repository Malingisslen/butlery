import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/family/household_trip.dart';

/// The device's copy of the signed-in person's own trip, and the household it
/// is in.
typedef OwnTripCopy = ({String householdId, HouseholdTrip trip});

/// The person's own trip kept on this device (hushållet del 5b), so the week
/// menu can show "Min resa" without a read. Keyed by the account, so another
/// account on the same phone reads nothing; [keyPrefix] is cleared by
/// `LocalUserDataRegistry` on every sign-out. Never throws: a failed read is
/// no copy, a failed write is logged.
class OwnTripStore {
  const OwnTripStore();

  static const String keyPrefix = 'own_trip_v1_';

  static String _key(String userId) => '$keyPrefix$userId';

  Future<OwnTripCopy?> read(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(userId));
      if (raw == null) return null;
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      final householdId = map['householdId'];
      final from = map['from'];
      final to = map['to'];
      if (householdId is! String || from is! String || to is! String) {
        return null;
      }
      return (
        householdId: householdId,
        trip: HouseholdTrip(
          uid: userId,
          from: HouseholdTrip.parseDay(from),
          to: HouseholdTrip.parseDay(to),
        ),
      );
    } catch (e) {
      AppLogger.warning('OwnTripStore: read failed ($e)');
      return null;
    }
  }

  Future<void> write(
    String userId, {
    required String householdId,
    required HouseholdTrip trip,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key(userId),
        jsonEncode({
          'householdId': householdId,
          'from': HouseholdTrip.formatDay(trip.from),
          'to': HouseholdTrip.formatDay(trip.to),
        }),
      );
    } catch (e) {
      AppLogger.warning('OwnTripStore: write failed ($e)');
    }
  }

  Future<void> clear(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(userId));
    } catch (e) {
      AppLogger.warning('OwnTripStore: clear failed ($e)');
    }
  }

  /// Every account's copy on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().where((k) => k.startsWith(keyPrefix))) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('OwnTripStore: clear failed ($e)');
    }
  }
}
