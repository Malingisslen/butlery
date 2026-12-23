import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/menu/dish_shortfall.dart';

/// [shortfall] as one sentence, naming only the demands that kept something
/// out.
String dishShortfallText(AppLocalizations l10n, DishShortfall shortfall) {
  final parts = [
    if (shortfall.unsafe > 0) l10n.dishShortfallUnsafe(shortfall.unsafe),
    if (shortfall.offWish > 0) l10n.dishShortfallOffWish(shortfall.offWish),
    if (shortfall.inWeek > 0) l10n.dishShortfallInWeek(shortfall.inWeek),
  ];
  return switch (parts) {
    [] => l10n.dishShortfallNoMore,
    [final one] => l10n.dishShortfallWhy(one),
    [...final first, final last] => l10n.dishShortfallWhy(
      l10n.dishShortfallJoin(first.join(', '), last),
    ),
  };
}
