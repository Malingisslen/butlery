import 'package:collection/collection.dart';

import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tagger_version.dart';

/// Which of a recipe's stored tagging and a new one it keeps. Every path that
/// saves a tagging asks this, so an older app, older ingredient data or a
/// failed lookup never takes away what a better tagging found (BUT-2709).
///
/// [sameRows] is whether both were read from the same ingredient lines; when
/// they were not, the stored one is about another dish.
TagResult keptTagResult({
  required TagResult? stored,
  required TagResult fresh,
  required bool sameRows,
}) {
  if (stored == null) return fresh;
  if (sameRows && _outranks(stored, fresh)) return stored;
  final staleAt = stored.staleAt;
  // What the ingredients were changed to was not known when this was tagged.
  if (staleAt != null && fresh.isBuiltBefore(staleAt)) {
    // A failed one is tagged again anyway, but the next must know the time.
    return fresh.hasFailed
        ? fresh.copyWith(staleAt: staleAt)
        : fresh.marked(staleAt: staleAt);
  }
  return fresh;
}

/// Whether two serialized recipe cores hold the same food: the lines, and the
/// baked-in parts, of which a missing one takes "free from" away.
bool isSameFood(Map<String, dynamic> a, Map<String, dynamic> b) =>
    const ['ingredients', 'embeddedParts'].every(
      (key) => const DeepCollectionEquality().equals(a[key], b[key]),
    );

bool _outranks(TagResult stored, TagResult fresh) {
  if (!stored.hasAnswer) return false;
  if (!fresh.hasAnswer) return true;
  final mine = TaggerStamp.parse(fresh.generatorVersion).version;
  if (mine != null &&
      TaggerStamp.parse(stored.generatorVersion).isNewerThan(mine)) {
    return true;
  }
  final storedAt = stored.ingredientsAt;
  return storedAt != null && fresh.isBuiltBefore(storedAt);
}
