import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/trailing_allergy.dart';
import 'package:butlery/services/menu/parser/unread_refusal.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/wish_text.dart';

/// The words a "utan" refuses that no list knows and nothing asks about:
/// "utan zhoug", "utan oost". They keep nothing out, so the wish has to say
/// they were not understood (BUT-2820).
List<String> unknownRefusals(
  List<RefusedSpan> refused, {
  required Set<String> leftOut,
  required List<TraceEntry> understood,
  required List<AllergyDoubt> doubts,
  required List<String> notUnderstood,
}) => {
  for (final (at, span) in refused.indexed)
    if (span.allergen == null &&
        span.token.length > 2 &&
        !_goesOnFromFood(refused, at, leftOut) &&
        !leftOut.contains(span.token) &&
        !pointsBack(span.token) &&
        !SearchTerms.isFiller(WishText.fold(span.token)) &&
        !understood.any((e) => e.label == 'inget ${span.token}') &&
        !doubts.any((d) => d.phrase.contains(span.token)) &&
        !notUnderstood.any((entry) => entry.contains(span.token)))
      span.token,
}.toList();

/// "Utan lök nästa gång": what follows a refused food with only a space
/// between is said of it, and is no food of its own.
bool _goesOnFromFood(List<RefusedSpan> refused, int at, Set<String> leftOut) {
  for (var i = at; i > 0; i--) {
    final before = refused[i - 1];
    if (before.end + 1 != refused[i].start) return false;
    if (before.allergen != null || leftOut.contains(before.token)) return true;
  }
  return false;
}
