// lib/repositories/firebase/modules/household_list_row_payload.dart

import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/restorable_rows.dart';

/// The documents a row on the household's list is written as (del 4).
///
/// Every write to `households/{hid}/lists/main/household_list_items` goes
/// through here, so each one carries what `firestore.rules` needs: a server
/// `updatedAt`, no claim, and `addedByUserId` naming
/// the writer on a row that is new and the stored creator on one that is not.
abstract final class HouseholdListRowPayload {
  /// The whole row: an add, an edit, a tick or Ångra.
  ///
  /// [exists] says whether the server already holds the row, as the last
  /// snapshot showed it. A row it holds keeps the creator it has, whoever
  /// writes; a new one names [writer]. A content edit against [before] keeps
  /// [before] as `previous`, and any other write leaves `previous` out, as on
  /// a person's own list.
  static Map<String, dynamic> row(
    UnifiedShoppingItem item, {
    required String writer,
    required bool exists,
    UnifiedShoppingItem? before,
    DateTime? now,
  }) {
    final source = before != null && RestorableRows.contentChanged(before, item)
        ? RestorableRows.withPrevious(before, item, now ?? clock.now())
        : item;
    final map = source.toFirestore();
    if (identical(source, item)) map.remove('previous');
    return {
      ...map,
      'addedByUserId': exists ? item.addedByUserId : writer,
      ..._noClaim,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// A row [writer] adds: their name on it as its creator, unless the
  /// server already holds it ([exists]), when its creator stays.
  static Map<String, dynamic> added(
    UnifiedShoppingItem item, {
    required String writer,
    required String? writerName,
    required bool exists,
    required DateTime now,
  }) => row(
    exists
        ? item
        : withFields(item, {
            'addedByUserId': writer,
            'addedByDisplayName': writerName,
            'addedAt': Timestamp.fromDate(item.addedAt ?? now),
          }),
    writer: writer,
    exists: exists,
  );

  /// An edit, a tick or an untick of a row by [writer]. [stored] is the row
  /// as the last snapshot showed it, null when it showed none. A tick names
  /// [writer] as the buyer; an untick clears the buyer.
  static ({Map<String, dynamic> payload, bool ticking}) changed(
    UnifiedShoppingItem item, {
    required String writer,
    required String? writerName,
    required UnifiedShoppingItem? stored,
    required DateTime now,
    UnifiedShoppingItem? before,
  }) {
    final previous = before ?? stored;
    final ticking = previous != null && !previous.bought && item.bought;
    final unticking = previous != null && previous.bought && !item.bought;
    final stamp = Timestamp.fromDate(now);
    final next = withFields(item, {
      if (ticking) ...{
        'purchasedByUserId': writer,
        'purchasedByDisplayName': writerName,
        'purchasedAt': stamp,
      },
      if (unticking) ...{
        'purchasedByUserId': null,
        'purchasedByDisplayName': null,
        'purchasedAt': null,
      },
      'lastModifiedByUserId': writer,
      'lastModifiedByDisplayName': writerName,
      'lastModifiedAt': stamp,
    });
    final payload = stored == null
        ? added(
            next,
            writer: writer,
            writerName: writerName,
            exists: false,
            now: now,
          )
        : row(
            next,
            writer: writer,
            exists: true,
            // A tick is not a content edit, so it keeps no `previous`.
            before: ticking || unticking ? null : before,
            now: now,
          );
    return (payload: payload, ticking: ticking && stored != null);
  }

  /// The fields a week's sync owns on a row it wrote earlier. Never `bought`
  /// or `purchasedBy*`, so a sync that has not seen someone's tick does not
  /// take it back.
  static Map<String, dynamic> generated(UnifiedShoppingItem item) => {
    'id': item.id,
    'name': item.name,
    'amount': item.amount,
    'unit': item.unit,
    'category': item.category,
    'note': item.note,
    'ingredientId': item.ingredientId,
    'generatedFrom': item.generatedFrom,
    'generatedAs': item.generatedAs,
    // Merged into the stored map, where a key left out keeps its old value,
    // so part 1 is written out too. A row for weeks sent together stays one,
    // but its last week can come off (BUT-2548).
    'origins': switch (item.origins) {
      final origins? => {
        ...origins.toMap(),
        'part': origins.part,
        if (origins.sent != null) 'lastWeek': origins.lastWeek,
      },
      null => null,
    },
    'pantryMark': item.pantryMark?.name,
    'updatedAt': FieldValue.serverTimestamp(),
  };

  /// The id a week's sync gives a new row: the same week, source and
  /// ingredient give the same id on every phone, so two phones writing the
  /// same week write one row, not two.
  static String generatedId(String week, String origin, String key) {
    final digest = sha1.convert(utf8.encode('$week|$origin|$key'));
    return 'hh-${digest.toString().substring(0, 24)}';
  }

  /// [item] with [fields] set as stored keys (dates as [Timestamp]). For the
  /// values `copyWith` cannot set: the id, the creator and the buyer.
  static UnifiedShoppingItem withFields(
    UnifiedShoppingItem item,
    Map<String, Object?> fields,
  ) => UnifiedShoppingItem.fromFirestore({...item.toFirestore(), ...fields});

  static const Map<String, Object?> _noClaim = {
    'assignedToUserId': null,
    'assignedToDisplayName': null,
    'assignedAt': null,
  };
}
