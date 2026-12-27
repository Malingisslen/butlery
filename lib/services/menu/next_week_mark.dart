/// What "Ta med nästa vecka" did, and what Ångra needs to take it back
/// (BUT-2541).
library;

/// How a mark ended. [notOffered]: neither the person's own recipe nor one
/// the household's wishes take. [full]: the household already holds as many
/// wishes as it may. [offline]: a household's wish needs the server.
enum NextWeekMarkOutcome {
  marked,
  alreadyMarked,
  notOffered,
  full,
  offline,
  failed,
}

/// How taking a mark back ended.
enum NextWeekUndo { undone, offline, failed }

class NextWeekMark {
  const NextWeekMark({
    required this.outcome,
    required this.recipeId,
    required this.title,
    this.ownerId,
    this.householdId,
    this.previousAt,
  });

  final NextWeekMarkOutcome outcome;
  final String recipeId;
  final String title;

  /// The recipe's owner; null when the mark was not offered.
  final String? ownerId;

  /// The household whose wish it is, or null for a mark on the own recipe.
  final String? householdId;

  /// The own recipe's earlier, outlived mark.
  final DateTime? previousAt;

  /// The dish is asked for next week, by this mark or an earlier one.
  bool get stands =>
      outcome == NextWeekMarkOutcome.marked ||
      outcome == NextWeekMarkOutcome.alreadyMarked;

  /// This mark is the one that asked for it, so Ångra may take it back.
  bool get created => outcome == NextWeekMarkOutcome.marked;
}
