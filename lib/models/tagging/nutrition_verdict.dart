import 'package:flutter/foundation.dart' show immutable;

import 'package:butlery/core/extensions/default_value_extensions.dart';

/// What the admin says about one row of the nutrition list (BUT-2499).
enum NutritionVerdictAction {
  ok('ok'),
  wrong('fel'),
  edit('edit');

  const NutritionVerdictAction(this.wireName);

  final String wireName;

  static NutritionVerdictAction? fromWire(Object? raw) {
    for (final a in values) {
      if (a.wireName == raw) return a;
    }
    return null;
  }
}

/// The four cells an edit replaces, as the CSV holds them: values travel
/// as text so the row's signature stays on raw cells.
@immutable
class NutritionRowEdit {
  const NutritionRowEdit({
    required this.foodId,
    required this.state,
    required this.gPerDl,
    required this.units,
  });

  final String foodId;
  final String state;
  final String gPerDl;
  final String units;

  Map<String, String> toMap() => {
    'foodId': foodId,
    'state': state,
    'gPerDl': gPerDl,
    'units': units,
  };

  static NutritionRowEdit? fromMap(Object? raw) {
    if (raw is! Map) return null;
    String cell(String k) => (raw[k]?.toString()).orEmpty();
    return NutritionRowEdit(
      foodId: cell('foodId'),
      state: cell('state'),
      gPerDl: cell('gPerDl'),
      units: cell('units'),
    );
  }
}

/// A verdict on one nutrition row: the row's key, its signature when the
/// admin looked at it, the action, a comment (required for [wrong]) and, for
/// [edit], the new cells. The server checks every value again.
@immutable
class NutritionVerdict {
  const NutritionVerdict({
    required this.rowKey,
    required this.sig,
    required this.action,
    this.comment = '',
    this.edit,
  });

  final String rowKey;
  final String sig;
  final NutritionVerdictAction action;
  final String comment;
  final NutritionRowEdit? edit;

  /// The verdict's keys of the creation document. Optional keys are left
  /// out, never written as null or empty, as the rules require.
  Map<String, Object> toFields() => {
    'rowKey': rowKey,
    'sig': sig,
    'action': action.wireName,
    if (comment.isNotEmpty) 'comment': comment,
    if (action == NutritionVerdictAction.edit && edit != null)
      'edit': edit!.toMap(),
  };

  static NutritionVerdict? fromFirestore(Map<String, dynamic> data) {
    final action = NutritionVerdictAction.fromWire(data['action']);
    if (action == null) return null;
    return NutritionVerdict(
      rowKey: (data['rowKey']?.toString()).orEmpty(),
      sig: (data['sig']?.toString()).orEmpty(),
      action: action,
      comment: (data['comment']?.toString()).orEmpty(),
      edit: NutritionRowEdit.fromMap(data['edit']),
    );
  }
}
