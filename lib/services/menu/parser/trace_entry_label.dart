import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';

/// [entry] as a chip shows it. The reader labels every refusal 'inget X' and
/// compares those labels, so only the shown text says "utan X".
String traceEntryText(TraceEntry entry, AppLocalizations l10n) {
  const refusal = 'inget ';
  const foods = {
    TraceCategory.allergen,
    TraceCategory.dietary,
    TraceCategory.cuisine,
    TraceCategory.format,
    TraceCategory.theme,
  };
  return foods.contains(entry.category) && entry.label.startsWith(refusal)
      ? l10n.menuChipWithout(entry.label.substring(refusal.length))
      : entry.label;
}
