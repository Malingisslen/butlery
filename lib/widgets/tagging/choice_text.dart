import 'package:butlery/l10n/app_localizations.dart';

/// "margarin", "margarin och havredryck", "margarin, havredryck och ris".
String choiceList(AppLocalizations l10n, List<String> items) {
  if (items.length < 2) return items.join();
  return l10n.choiceListAnd(
    items.sublist(0, items.length - 1).join(', '),
    items.last,
  );
}

/// "Fritt med margarin och havredryck" (BUT-2483).
String choiceFreeWith(AppLocalizations l10n, List<String> picks) =>
    l10n.choiceFreeWith(choiceList(l10n, picks));
