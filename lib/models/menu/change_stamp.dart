import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/types/app_timestamp.dart';

/// Who last changed a dish or a household week, and when by the clock of the
/// phone that saved it (BUT-2561). The app writes it and any member's client
/// can forge it, so it is shown as a courtesy and never decides a permission,
/// an audit, a moderation case or a dispute.
class ChangeStamp {
  final String by;
  final DateTime at;

  const ChangeStamp({required this.by, required this.at});

  /// The stamp stored under [byKey] and [atKey] of [data], or null unless
  /// both halves are there with the right types: a stored pair is written
  /// together, so half a pair or a value of another type is not a stamp.
  static ChangeStamp? fromMap(
    Map<String, dynamic> data, {
    required String byKey,
    required String atKey,
  }) {
    final by = data[byKey];
    final at = data[atKey];
    if (by is! String || by.isEmpty) return null;
    final DateTime when;
    if (at is Timestamp) {
      when = at.toDate();
    } else if (at is DateTime) {
      when = at;
    } else {
      return null;
    }
    return ChangeStamp(by: by, at: when);
  }

  Map<String, dynamic> toMap({required String byKey, required String atKey}) =>
      {byKey: by, atKey: AppTimestamp.fromDateTime(at).toFirestore()};

  bool isOlderThan(Duration age, DateTime now) =>
      at.isBefore(now.subtract(age));

  @override
  bool operator ==(Object other) =>
      other is ChangeStamp && other.by == by && other.at.isAtSameMomentAs(at);

  @override
  int get hashCode => Object.hash(by, at.toUtc());
}
