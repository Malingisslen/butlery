import 'package:flutter/foundation.dart';

import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';

/// What the row under "Portioner" says.
enum PortionAmountsStatus { hidden, offer, recalculated }

typedef _Origin = ({String text, int portions});

/// How many portions the edit form's ingredient amounts are stated for, and
/// the recalculation the user asks for. Nothing here changes a line unasked.
///
/// A recalculated line is scaled from the text it was first written as, so
/// several recalculations do not compound rounding. A line no longer matching
/// what was written here has been typed by hand: it is taken as stated for
/// [basis], and Ångra is withdrawn.
class PortionAmounts {
  /// Null means unknown: no row, nothing to recalculate.
  int? basis;

  /// Keyed by the recalculated text.
  Map<String, List<_Origin>> _origins = {};

  ({
    int previousBasis,
    Map<String, List<_Origin>> previousOrigins,
    List<String> before,
    List<String> after,
  })?
  _last;

  void reset(int? portions) {
    basis = portions != null && portions > 0 ? portions : null;
    _origins = {};
    _last = null;
  }

  static List<String> _filled(List<String> lines) => [
    for (final l in lines)
      if (l.trim().isNotEmpty) l,
  ];

  PortionAmountsStatus status(int? portions, List<String> lines) {
    final filled = _filled(lines);
    if (basis == null ||
        portions == null ||
        FormValidators.portions()('$portions') != null ||
        filled.isEmpty) {
      return PortionAmountsStatus.hidden;
    }
    if (portions != basis) return PortionAmountsStatus.offer;
    final last = _last;
    return last != null && listEquals(filled, last.after)
        ? PortionAmountsStatus.recalculated
        : PortionAmountsStatus.hidden;
  }

  /// [lines] restated for [portions]; blank lines are left where they are.
  List<String> recalculate(int portions, List<String> lines) {
    if (status(portions, lines) != PortionAmountsStatus.offer) return lines;
    final from = basis!;
    final known = {
      for (final e in _origins.entries) e.key: List.of(e.value),
    };
    final written = <String, List<_Origin>>{};
    final result = [
      for (final line in lines)
        if (line.trim().isEmpty)
          line
        else
          _scale(known, written, line, from, portions),
    ];
    _last = (
      previousBasis: from,
      previousOrigins: _origins,
      before: _filled(lines),
      after: _filled(result),
    );
    _origins = written;
    basis = portions;
    return result;
  }

  static String _scale(
    Map<String, List<_Origin>> known,
    Map<String, List<_Origin>> written,
    String line,
    int from,
    int to,
  ) {
    final matches = known[line];
    final origin = matches != null && matches.isNotEmpty
        ? matches.removeAt(0)
        : (text: line, portions: from);
    final next = PortionScalerLogic.scaleIngredients(
      [origin.text],
      origin.portions,
      to,
      false,
    ).single;
    (written[next] ??= []).add(origin);
    return next;
  }

  /// [lines] as they were before the last recalculation.
  List<String> undo(int? portions, List<String> lines) {
    if (status(portions, lines) != PortionAmountsStatus.recalculated) {
      return lines;
    }
    final last = _last!;
    final before = last.before.iterator;
    final result = [
      for (final line in lines)
        if (line.trim().isNotEmpty && before.moveNext())
          before.current
        else
          line,
    ];
    basis = last.previousBasis;
    _origins = last.previousOrigins;
    _last = null;
    return result;
  }
}
