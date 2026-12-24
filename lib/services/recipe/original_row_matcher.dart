import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/cache/recipe_text_normalizer.dart';
import 'package:butlery/utils/text/import_fractions.dart';

/// One ingredient row or step, as the comparison with the original sees it.
class OriginalRow {
  const OriginalRow({
    required this.text,
    required this.name,
    this.section,
    this.locked = false,
  });

  final String text;
  final String name;
  final String? section;

  /// Belongs to another recipe baked into this one, so it is neither compared
  /// nor written next to.
  final bool locked;
}

/// How the original's rows (by index) stand against the owner's.
class RowMatches {
  const RowMatches({
    required this.same,
    required this.different,
    required this.covered,
  });

  final Map<int, int> same;
  final Map<int, int> different;

  /// The original's steps the owner has inside a longer step of their own.
  final Set<int> covered;
}

/// A row of the merged list: the owner's own when [originalIndex] is null.
class MergedRow {
  const MergedRow({this.mineIndex, this.originalIndex, this.section});

  final int? mineIndex;
  final int? originalIndex;
  final String? section;
}

/// [text] without what never makes two rows differ: case, spacing, the way a
/// half or a range is written, a full stop at the end.
String rowKey(String text) => ImportFractions.line(text.trim())
    .toLowerCase()
    .replaceAll(RegExp('[–—]'), '-')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceFirst(RegExp(r'[.,;:]+$'), '')
    .trim();

/// Pairs the original's rows with the owner's, so that a row the owner has
/// rewritten or swapped is shown against the one it came from.
class OriginalRowMatcher {
  const OriginalRowMatcher._();

  static final _word = RegExp(r'[a-zåäöéèüæø0-9]+', caseSensitive: false);
  static const _fillers = {'och', 'eller', 'till', 'med', 'i', 'en', 'ett'};

  /// [names] compares ingredients by what they are; steps go by their words.
  static RowMatches match({
    required List<OriginalRow> mine,
    required List<OriginalRow> original,
    required bool names,
  }) {
    final same = <int, int>{};
    final different = <int, int>{};
    final covered = <int>{};
    final free = {
      for (var j = 0; j < mine.length; j++)
        if (!mine[j].locked) j,
    };

    void pairBy(
      Map<int, int> into,
      double Function(OriginalRow original, OriginalRow mine) score,
    ) {
      final candidates = <({int i, int j, double score})>[
        for (var i = 0; i < original.length; i++)
          if (!same.containsKey(i) && !different.containsKey(i))
            for (final j in free)
              if (score(original[i], mine[j]) case final s when s > 0)
                (
                  i: i,
                  j: j,
                  score:
                      s +
                      (_sameSection(original[i], mine[j]) ? 0.01 : 0) -
                      (i - j).abs() * 0.0001,
                ),
      ]..sort((a, b) => b.score.compareTo(a.score));
      final taken = <int>{};
      for (final c in candidates) {
        if (taken.contains(c.i) || !free.contains(c.j)) continue;
        into[c.i] = c.j;
        taken.add(c.i);
        free.remove(c.j);
      }
    }

    pairBy(same, (o, m) => _sameText(o.text, m.text) ? 1 : 0);
    if (names) {
      pairBy(different, (o, m) {
        final a = _nameOf(o);
        return a.isNotEmpty && a == _nameOf(m) ? 1 : 0;
      });
      pairBy(different, (o, m) => _nameLikeness(_nameOf(o), _nameOf(m)));
    } else {
      for (var i = 0; i < original.length; i++) {
        final key = rowKey(original[i].text);
        if (same.containsKey(i) || key.isEmpty) continue;
        if (mine.any((m) => !m.locked && rowKey(m.text).contains(key))) {
          covered.add(i);
        }
      }
      pairBy(
        different,
        (o, m) => covered.contains(original.indexOf(o))
            ? 0
            : _stepLikeness(o.text, m.text),
      );
    }
    _pairByPlace(
      mine: mine,
      original: original,
      same: same,
      different: different,
      covered: covered,
      free: free,
    );
    return RowMatches(same: same, different: different, covered: covered);
  }

  /// Rows nothing matched, between the same neighbours, as many on each side
  /// and with the same measure ("2 dl grädde", "2 dl havredryck"), stand in for
  /// each other.
  static void _pairByPlace({
    required List<OriginalRow> mine,
    required List<OriginalRow> original,
    required Map<int, int> same,
    required Map<int, int> different,
    required Set<int> covered,
    required Set<int> free,
  }) {
    final known = {...same, ...different};
    bool unmatched(int i) => !known.containsKey(i) && !covered.contains(i);
    var i = 0;
    while (i < original.length) {
      if (!unmatched(i)) {
        i++;
        continue;
      }
      var end = i;
      while (end < original.length && unmatched(end)) {
        end++;
      }
      final before = i == 0 ? -1 : known[i - 1] ?? -1;
      final after = end == original.length
          ? mine.length
          : known[end] ?? mine.length;
      final low = before < after ? before : after;
      final high = before < after ? after : before;
      final between = [
        for (var j = low + 1; j < high; j++)
          if (free.contains(j)) j,
      ];
      final start = i;
      if (between.length == end - start &&
          Iterable<int>.generate(between.length).every(
            (k) =>
                _sameMeasure(original[start + k].text, mine[between[k]].text),
          )) {
        for (var k = 0; k < between.length; k++) {
          different[start + k] = between[k];
        }
        free.removeAll(between);
      }
      i = end;
    }
  }

  static bool _sameMeasure(String a, String b) {
    final left = rowKey(a).split(' ');
    final right = rowKey(b).split(' ');
    return left.length > 2 &&
        right.length > 2 &&
        RegExp('[0-9½¼¾⅓⅔]').hasMatch(left.first) &&
        left[0] == right[0] &&
        left[1] == right[1];
  }

  /// The owner's rows with [chosen] rows of the original put in: in place of
  /// the row they differ from, or beside the row they follow in the original.
  static List<MergedRow> merge({
    required List<OriginalRow> mine,
    required List<OriginalRow> original,
    required RowMatches matches,
    required Set<int> chosen,
  }) {
    final rows = [
      for (var j = 0; j < mine.length; j++)
        MergedRow(mineIndex: j, section: mine[j].section),
    ];
    final paired = {...matches.same, ...matches.different};
    final slots = <int, MergedRow>{
      for (final entry in paired.entries) entry.key: rows[entry.value],
    };
    for (final i in matches.different.keys) {
      if (!chosen.contains(i)) continue;
      final old = slots[i]!;
      final replaced = MergedRow(
        mineIndex: old.mineIndex,
        originalIndex: i,
        section: old.section,
      );
      rows[rows.indexOf(old)] = replaced;
      slots[i] = replaced;
    }

    MergedRow? nearest(int i, int step, {String? inSection}) {
      for (var k = i + step; k >= 0 && k < original.length; k += step) {
        if (inSection != null && !_sameName(original[k].section, inSection)) {
          continue;
        }
        final slot = slots[k];
        if (slot != null) return slot;
      }
      return null;
    }

    final added = [
      for (final i in chosen)
        if (!paired.containsKey(i)) i,
    ]..sort();
    for (final i in added) {
      final section = original[i].section;
      final before = nearest(i, -1, inSection: section);
      final after = nearest(i, 1, inSection: section);
      final int at;
      final String? under;
      if (before != null) {
        at = rows.indexOf(before) + 1;
        under = before.section;
      } else if (after != null) {
        at = rows.indexOf(after);
        under = after.section;
      } else {
        final last = section == null
            ? -1
            : rows.lastIndexWhere((r) => _sameName(r.section, section));
        final intoPart =
            last >= 0 &&
            rows[last].mineIndex != null &&
            mine[rows[last].mineIndex!].locked;
        if (last >= 0 && !intoPart) {
          at = last + 1;
          under = rows[last].section;
        } else {
          at = rows.length;
          under = intoPart ? null : section;
        }
      }
      final row = MergedRow(originalIndex: i, section: under);
      rows.insert(at, row);
      slots[i] = row;
    }
    return rows;
  }

  static bool _sameSection(OriginalRow a, OriginalRow b) =>
      _sameName(a.section, b.section);

  static bool _sameName(String? a, String? b) =>
      a.orEmpty().trim().toLowerCase() == b.orEmpty().trim().toLowerCase();

  static bool _sameText(String a, String b) {
    final left = rowKey(a);
    final right = rowKey(b);
    if (left.isEmpty) return false;
    if (left == right) return true;
    // "mjölk, 2 dl" and "2 dl mjölk" hold the same words.
    String words(String s) =>
        (s.split(RegExp(r'[\s,]+'))
              ..removeWhere((w) => w.isEmpty)
              ..sort())
            .join(' ');
    return left.length < 60 && words(left) == words(right);
  }

  static String _nameOf(OriginalRow row) =>
      RecipeTextNormalizer.normalizeIngredientName(
        row.name,
      ).replaceAll(RegExp(r'[.,;:]+$'), '').trim();

  static List<String> _words(String text) => [
    for (final m in _word.allMatches(text.toLowerCase()))
      if (!_fillers.contains(m[0])) m[0]!,
  ];

  static double _nameLikeness(String a, String b) {
    final left = _words(a);
    final right = _words(b);
    if (left.isEmpty || right.isEmpty) return 0;
    final shared = left.toSet().intersection(right.toSet()).length;
    final longest = left.length > right.length ? left.length : right.length;
    final shortest = left.length < right.length ? left.length : right.length;
    final share = shared / longest;
    // "riven ost" and "riven citron" share a word but not the food.
    final sameFood = shared == shortest || left.last == right.last;
    return sameFood && (shared == shortest || share >= 0.5) ? share : 0;
  }

  static double _stepLikeness(String a, String b) {
    final left = _words(a).toSet();
    final right = _words(b).toSet();
    if (left.isEmpty || right.isEmpty) return 0;
    final share =
        2 * left.intersection(right).length / (left.length + right.length);
    return share >= 0.5 ? share : 0;
  }
}
