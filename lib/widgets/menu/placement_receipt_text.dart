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
  WishTally? tally,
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
  return withTally(l10n, message, tally);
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
String withTally(AppLocalizations l10n, String message, WishTally? tally) =>
    tally == null
    ? message
    : _joined(message, l10n.menuTallySafeCards(tally.met, tally.of));

String _joined(String message, String next) =>
    '$message${message.endsWith('.') ? '' : '.'} $next';
