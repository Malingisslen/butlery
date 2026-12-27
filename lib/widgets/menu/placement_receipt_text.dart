import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_labels.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/menu/dish_shortfall_text.dart';

/// The receipt after a suggestion's dishes, and boxes, landed in the week.
String autoPlacedText(
  AppLocalizations l10n, {
  required int placed,
  required int boxes,
  MenuPartialOutcome? partial,
  WishTallies? tallies,
  int leftoverEvenings = 0,
  LeftoverOutcome? leftovers,
}) {
  final plain =
      leftoverEvenings > 0 && boxes == 0 && partial == null && placed > 0;
  final message = plain
      ? withTallies(
          l10n,
          l10n.menuAutoPlacedLeftoversToast(placed, leftoverEvenings),
          tallies,
        )
      : _placedText(
          l10n,
          placed: placed,
          boxes: boxes,
          partial: partial,
          tallies: tallies,
        );
  // "X av Y" already counts the dinners leftovers took over, so those are
  // named as part of X rather than added to it.
  final counted = partial != null && boxes == 0 && placed > 0
      ? (leftovers?.replacedRecipeIds.length ?? 0).clamp(0, leftoverEvenings)
      : 0;
  return withLeftovers(
    l10n,
    counted > 0
        ? _joined(message, l10n.menuAutoPlacedLeftoversAmong(counted))
        : message,
    evenings: plain ? 0 : leftoverEvenings - counted,
    outcome: leftovers,
  );
}

/// [message] with the evenings of leftovers it has not counted, and what was
/// wished for that did not fit (BUT-2540).
String withLeftovers(
  AppLocalizations l10n,
  String message, {
  required int evenings,
  LeftoverOutcome? outcome,
}) {
  var text = evenings > 0
      ? _joined(message, l10n.menuAutoPlacedLeftoversExtra(evenings))
      : message;
  if (outcome != null && outcome.missesSome) {
    final days = outcome.missingDays.toList()
      ..sort((a, b) => a.index - b.index);
    text = _joined(
      text,
      days.isEmpty
          ? l10n.menuLeftoversMissed
          : l10n.menuLeftoversMissedDays(
              days.map((d) => leftoverDayName(l10n, d)).join(', '),
            ),
    );
  }
  return text;
}

String _placedText(
  AppLocalizations l10n, {
  required int placed,
  required int boxes,
  required MenuPartialOutcome? partial,
  required WishTallies? tallies,
}) {
  if (placed == 0) return l10n.menuAutoPlacedBoxesOnlyToast(boxes);
  final message = boxes > 0
      ? withWhyFew(
          l10n,
          l10n.menuAutoPlacedWithBoxesToast(placed, boxes),
          partial,
        )
      : partial == null
      ? l10n.menuAutoPlacedToast(placed)
      : withWhyFew(
          l10n,
          l10n.menuAutoPlacedPartialToast(partial.found, partial.requested),
          partial,
        );
  return withTallies(l10n, message, tallies);
}

/// [message] with what kept the other dishes out, when that is known.
String withWhyFew(
  AppLocalizations l10n,
  String message,
  MenuPartialOutcome? partial,
) => switch (partial?.why) {
  final why? => _joined(message, dishShortfallText(l10n, why)),
  null => message,
};

/// [message] with how far the week came toward the wish, when it fell short.
String withTallies(
  AppLocalizations l10n,
  String message,
  WishTallies? tallies,
) {
  var text = message;
  if (tallies?.safe case final t?) {
    text = _joined(text, l10n.menuTallySafeCards(t.met, t.of));
  }
  if (tallies?.cheap case final t?) {
    text = _joined(text, l10n.menuTallyCheap(t.met, t.of));
  }
  return text;
}

String _joined(String message, String next) => afterSentence(message, next);

/// [message] with [next] as its own sentence after it.
String afterSentence(String message, String next) =>
    '$message${message.endsWith('.') ? '' : '.'} $next';
