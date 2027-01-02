/// What a dish cell says in its corner, and the room that takes.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';

/// What the corner of a dish cell says.
class CalendarCellMarks {
  const CalendarCellMarks({
    this.isNew = false,
    this.allergenUnsafe = false,
    this.party = false,
    this.presentCount,
    this.placementOrder,
    this.lunchbox = false,
    this.leftovers = false,
    this.unjudged = false,
    this.fixedDayBroken = false,
    this.swappedFrom,
    this.dishSwap = false,
    this.cookName,
    this.changeNote,
  });

  final bool isNew;
  final bool allergenUnsafe;

  /// The cell stands for a party, so its warning may be about a guest.
  final bool party;

  /// The cook's name on a household week, drawn as a letter box; null when
  /// nobody cooks or the name cannot be told.
  final String? cookName;

  /// "Ändrad av Erik i dag" on a household week, drawn as a dot (V-162).
  final String? changeNote;

  /// Name of the dish "Byt rätt" replaced; null when none was.
  final String? swappedFrom;

  /// The dish is cooked with a swapped food.
  final bool dishSwap;

  /// The dish does not clear the allergen demand of the fixed day on its
  /// place (BUT-2490).
  final bool fixedDayBroken;

  /// The lunch is a lunchbox (BUT-2486).
  final bool lunchbox;

  /// An evening of leftovers (BUT-2540). Its mark shares the second line.
  final bool leftovers;

  /// The dish could not be checked for allergens, so it is never drawn as
  /// safe (BUT-2486).
  final bool unjudged;

  /// How many are home; null when it is everyone.
  final int? presentCount;

  /// 1-based order of the automatic placement, or null.
  final int? placementOrder;

  /// Two or more marks in the corner take too much of the name's line to
  /// leave a long word readable.
  bool get holdsSeveralMarks =>
      [
        placementOrder != null,
        lunchbox,
        allergenUnsafe,
        fixedDayBroken,
        unjudged,
        presentCount != null,
        cookName != null,
        changeNote != null,
        isNew,
      ].where((shown) => shown).length >
      1;

  /// Room the corner takes from the first line of the name. The dot overlays
  /// the line instead: it does not push the name aside. The swap mark has a
  /// line of its own under the name, where no word of the name can reach it,
  /// so the name keeps its type size in a narrow column.
  /// The widths are approximations of each mark's painted width, not derived
  /// from the text scale.
  double get reservedWidth =>
      (allergenUnsafe ? 18.0 : 0) +
      (unjudged ? 18.0 : 0) +
      (fixedDayBroken ? 18.0 : 0) +
      (lunchbox ? 18.0 : 0) +
      (presentCount != null ? 28.0 : 0) +
      (cookName != null ? AvatarCircleSize.inline.pixels : 0) +
      (changeNote != null ? 14.0 : 0) +
      (placementOrder != null ? _kOrderRoom : 0);

  /// The room the corner really takes. A number grows with the text, and the
  /// dot pushes the mark beside it toward the name; [reservedWidth] knows
  /// neither.
  double drawnWidth(BuildContext context) {
    final reserved = reservedWidth;
    if (reserved == 0) return 0;
    final number = placementOrder == null
        ? 0.0
        : singleLineWidth(context, '$placementOrder', AppTextStyles.labelSmall);
    return reserved +
        math.max(0, number + AppDimensions.space4 - _kOrderRoom) +
        (isNew ? CalendarNewDot.size + AppDimensions.space4 : 0);
  }
}

const double _kOrderRoom = 14;
