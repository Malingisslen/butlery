import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_together_doubt.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';

/// A caption without line breaks, taken apart.
class SplitText {
  const SplitText(
    this.before,
    this.rows,
    this.steps,
    this.doubt, {
    this.portions = '',
  });

  /// What stands over the list: the title and the talk.
  final String before;

  /// A heading inside the list ends in ":".
  final List<String> rows;
  final String steps;

  /// "4 portioner", as written beside the list's heading.
  final String portions;

  /// Why the split is not to be trusted, or null.
  final String? doubt;
}

/// Finds the rows and the steps in a caption that lost its line breaks, as
/// TikTok's do, by where amounts, foods and headings stand.
///
/// A row lost or glued to another could hide an allergen, so any sign that a
/// split went wrong is a [SplitText.doubt], and the AI reads the text instead.
abstract final class RunTogetherSplitter {
  static SplitText split(String raw) {
    if (raw.length > RunTogetherSigns.maxLength ||
        RunTogetherSigns.number.allMatches(raw).length >
            RunTogetherSigns.maxNumbers) {
      return const SplitText('', [], '', 'too-long');
    }
    var text = raw
        .replaceAll(
          RegExp(r'[\p{Zs}\u200B-\u200F\u2060\u3164]', unicode: true),
          ' ',
        )
        .replaceAll(RunTogetherSigns.emoji, ' ${RunTogetherSigns.gap} ')
        .replaceAll(
          RegExp(r'[ \t]*[\n\u2028\u2029\r]\s*|[ ]{2,}|\t+'),
          ' ${RunTogetherSigns.gap} ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(
          RegExp('(?:${RunTogetherSigns.gap} ?)+'),
          '${RunTogetherSigns.gap} ',
        )
        .trim()
        .replaceFirst(RunTogetherSigns.tags, '')
        .replaceAll('${RunTogetherSigns.gap} )', ')');
    text = text.replaceAll(
      RegExp(r'https?://\S+|www\.\S+'),
      RunTogetherSigns.gap,
    );

    final heads = RunTogetherSigns.listHead.allMatches(text).where((m) {
      final near = text.substring(
        m.end,
        m.end + 70 > text.length ? text.length : m.end + 70,
      );
      return RunTogetherSigns.signOf(
        '[\\d${RunTogetherSigns.frac}•]',
      ).hasMatch(near);
    }).toList();
    // The last heading before the first dense run of amounts; "Recipe:" is
    // often followed by "Ingredients:".
    final dense = _denseRun(text, 0);
    int? from;
    String? startDoubt;
    if (heads.isNotEmpty) {
      var pick = heads.first;
      for (final h in heads) {
        if (h.start - pick.end < 12) pick = h;
      }
      from = pick.end;
      if (dense != null && dense < pick.start - 40) {
        startDoubt = 'list-before-heading';
      }
    } else if (dense != null) {
      from = dense;
      final before = text.substring(0, dense).trimRight();
      if (before.isNotEmpty &&
          !RunTogetherSigns.signOf(
            r'[:.!?)' + RunTogetherSigns.gap + r'-]$',
          ).hasMatch(before)) {
        startDoubt = 'before';
      }
    }
    if (from == null) return SplitText(_clean(text), const [], '', 'no-start');

    var rest = text.substring(from).trimLeft();
    final portions = _clean(
      RunTogetherSigns.portions.stringMatch(rest).orEmpty(),
    );
    rest = rest.replaceFirst(RunTogetherSigns.portions, '');
    var cut = _end(rest);
    final stop = RunTogetherSigns.listStop.firstMatch(rest)?.start;
    if (stop != null && (cut == null || stop < cut.$1)) cut = (stop, stop);
    final list = cut == null ? rest : rest.substring(0, cut.$1);
    var steps = cut == null ? '' : rest.substring(cut.$2);
    final (:rows, :bulleted) = _rows(list.trim());
    if (cut == null && rows.length > 3) {
      // "Maizena Laxen kör jag i ugnen på 200°C": talk after the last row.
      final talk = rows.indexWhere(
        (x) => RunTogetherSigns.talk.hasMatch(
          x.replaceAll(RegExp(r'\([^)]*\)'), ' '),
        ),
        3,
      );
      if (talk > 0) {
        steps = rows.sublist(talk).join(' ');
        rows.removeRange(talk, rows.length);
      }
    }
    return SplitText(
      _clean(text.substring(0, from)),
      rows,
      _clean(steps),
      startDoubt ??
          RunTogetherDoubt.of(rows, bulleted) ??
          (_denseRun(steps, 0) != null && _denseRows(steps)
              ? 'second-list'
              : null),
      portions: portions,
    );
  }

  static bool _upper(String s) => RegExp(r'^\p{Lu}', unicode: true).hasMatch(s);

  static String _clean(String s) => s
      .replaceAll(RunTogetherSigns.gap, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static (int, int)? _end(String rest) {
    final head = RunTogetherSigns.stepsHead.firstMatch(rest);
    (int, int)? best = head == null ? null : (head.start, head.end);
    for (final m in RunTogetherSigns.sentence.allMatches(rest)) {
      if (best != null && m.start >= best.$1) break;
      final before = _clean(rest.substring(0, m.start));
      final first = m.group(1)!.toLowerCase();
      if (!RunTogetherSigns.innerAmount.hasMatch(before) ||
          PostFoodWords.isFood(first) ||
          RunTogetherSigns.describes.hasMatch(first) ||
          RunTogetherSigns.lead.hasMatch(rest.substring(m.start))) {
        continue;
      }
      best = (m.start, m.start);
      break;
    }
    for (final m in RunTogetherSigns.stepVerb.allMatches(rest)) {
      if (best != null && m.start >= best.$1) break;
      final before = _clean(rest.substring(0, m.start));
      if (before.isEmpty || !RunTogetherSigns.innerAmount.hasMatch(before)) {
        continue;
      }
      final last = before.split(' ').last;
      // "Seasoning Mix", "Heavy Cream": the second word of a name.
      if (!rest
              .substring(0, m.start)
              .trimRight()
              .endsWith(RunTogetherSigns.gap) &&
          RunTogetherSigns.signOf(
            r'^\p{Lu}\p{Ll}+$',
            cs: true,
          ).hasMatch(last) &&
          !PostFoodWords.isFood(last.toLowerCase())) {
        continue;
      }
      if (RunTogetherSigns.joins.contains(last.toLowerCase()) ||
          last == '-' ||
          last == '•') {
        if (last == '-' || last == '•') return (m.start, m.start);
        continue;
      }
      return (m.start, m.start);
    }
    return best;
  }

  /// Where three amounts with units follow close on each other.
  static int? _denseRun(String text, int from) {
    final at = <int>[];
    for (final m in RunTogetherSigns.wordStart.allMatches(text, from)) {
      final a = RunTogetherSigns.amount.firstMatch(
        text.substring(
          m.start,
          m.start + 60 > text.length ? text.length : m.start + 60,
        ),
      );
      if (a == null) continue;
      if (at.isNotEmpty && m.start < at.last + 4) continue;
      if (at.isNotEmpty) {
        final between = text.substring(at.last, m.start);
        if (between.trim().split(' ').length > 9 ||
            RunTogetherSigns.signOf(
              r'\p{L}{3,}[.!?](?:\s|$)',
            ).hasMatch(between)) {
          at.clear();
        }
      }
      at.add(m.start);
      if (at.length >= 3 &&
          at
                  .where(
                    (i) =>
                        RunTogetherSigns.amount
                            .firstMatch(text.substring(i))!
                            .group(1) !=
                        null,
                  )
                  .length >=
              2) {
        return at.first;
      }
    }
    return null;
  }

  static bool _denseRows(String steps) {
    final at = _denseRun(steps, 0)!;
    // "Add 2 cups flour, 1 tsp salt and 1 egg" repeats the list in a sentence.
    final piece = steps.substring(
      at,
      at + 90 > steps.length ? steps.length : at + 90,
    );
    return !piece.contains(', ') &&
        !RunTogetherSigns.signOf(r'\s(?:and|och)\s').hasMatch(piece);
  }

  static ({List<String> rows, bool bulleted}) _rows(String list) {
    final cuts = <int>{0};
    var marks = <int>[];
    for (final b in const ['•', '*', '▪', '●', '✔', '-', '–']) {
      final found = [
        for (final m in RunTogetherSigns.signOf(
          '(?<=^|[\\s${RunTogetherSigns.gap}])${RegExp.escape(b)}(?=[\\s${RunTogetherSigns.gap}]*[^\\s${RunTogetherSigns.gap}])',
        ).allMatches(list))
          m.start,
      ];
      final dash = b == '-' || b == '–';
      if (dash &&
          !RunTogetherSigns.signOf(
            '^(?:[^:]{0,40}:)?[\\s${RunTogetherSigns.gap}]*$b',
          ).hasMatch(list)) {
        continue;
      }
      if (found.length > marks.length) marks = found;
    }
    final bulleted = marks.length >= 3;
    var depth = 0;
    for (var i = 0; i < list.length; i++) {
      final c = list[i];
      if (c == '(') depth++;
      if (c == ')' && depth > 0) depth--;
      if (depth > 0 ||
          i == 0 ||
          !(list[i - 1] == ' ' || list[i - 1] == RunTogetherSigns.gap)) {
        continue;
      }
      if (c == ' ' ||
          c == RunTogetherSigns.gap ||
          c == '+' ||
          c == '&' ||
          c == ')' ||
          c == ',') {
        continue;
      }
      if (bulleted && marks.contains(i)) {
        cuts.add(i);
        continue;
      }
      final from = cuts.reduce((a, b) => a > b ? a : b);
      final raw = list.substring(from, i);
      // Read again for every word, so a text that never ends a row must stop.
      // No rows is a doubt.
      if (raw.length > RunTogetherSigns.maxRow) {
        return (rows: const [], bulleted: bulleted);
      }
      final row = _clean(
        raw,
      ).replaceFirst(RunTogetherSigns.signOf(r'^[•*▪●✔-]\s*'), '');
      if (row.isEmpty) continue;
      final here = list.substring(i);
      final gap = raw.trimRight().endsWith(RunTogetherSigns.gap);
      final last = row.split(' ').last.toLowerCase();
      final bareLast = last.replaceAll(RegExp(r'[.:]'), '');
      final joined =
          RunTogetherSigns.joins.contains(last) ||
          RunTogetherSigns.joins.contains(bareLast) ||
          last.endsWith(',') ||
          last.endsWith('+') ||
          last.endsWith('-');
      final heading = !_upper(here)
          ? null
          : RunTogetherSigns.heading.firstMatch(here) ??
                RunTogetherSigns.forServing.firstMatch(here) ??
                RunTogetherSigns.knownHeading.firstMatch(here) ??
                _caps(list, here);
      if (heading != null && !joined) {
        cuts.add(i);
        continue;
      }
      if (row.endsWith(':') && _upper(row) && !row.contains(RegExp(r'\d')) ||
          _whole(row, list.substring(i))) {
        cuts.add(i);
        continue;
      }
      if (bulleted) continue;
      final amount = RunTogetherSigns.amount.firstMatch(here);
      final hasFood = PostFoodWords.foodsIn(row).isNotEmpty;
      final named = RunTogetherSigns.signOf(
        r'\p{L}{2}',
      ).hasMatch(row.replaceFirst(RunTogetherSigns.amount, ''));
      if (amount != null) {
        if (!named ||
            (joined &&
                !(gap &&
                    !last.endsWith(',') &&
                    !RunTogetherSigns.ties.contains(last)))) {
          continue;
        }
        // "1 | 1/2 c.": one number.
        if (RegExp(r'^\d+$').hasMatch(last) &&
            RunTogetherSigns.signOf(
              '^(?:\\d\\s?/|[${RunTogetherSigns.frac}])',
            ).hasMatch(here)) {
          continue;
        }
        final after = here.substring(amount.end).trimLeft();
        // "Philadelphia 200g 1 påse": an amount after its food.
        if (amount.group(1) != null &&
            !RegExp(r'\d').hasMatch(row) &&
            (after.isEmpty ||
                RunTogetherSigns.amount.hasMatch(after) ||
                after.startsWith(RunTogetherSigns.gap) ||
                after.startsWith('(') &&
                    !RunTogetherSigns.signOf(
                      '^\\(\\s*(?:ca\\s*)?[\\d${RunTogetherSigns.frac}]',
                    ).hasMatch(after) ||
                _upper(after))) {
          continue;
        }
        cuts.add(i);
        continue;
      }
      if (joined ||
          !named ||
          RegExp(r'\d$').hasMatch(last) ||
          RunTogetherSigns.unitWord.hasMatch(last)) {
        continue;
      }
      if (RunTogetherSigns.signOf(
        r'^(?:eller|or|och|and|i|in|med|with|av|of|till|to|för|for|som|from|från|at|per)\s',
      ).hasMatch(here)) {
        continue;
      }
      final upper = _upper(here);
      final lastRaw = row.split(' ').last;
      final english = !RunTogetherSigns.swedish.hasMatch(list);
      // English writes one food in several words ("chicken broth").
      final over = _finished(row, last);
      final done =
          over &&
          (!english ||
              last.endsWith(')') ||
              _endsPrepared(row, last) ||
              RunTogetherSigns.purpose.hasMatch(row) ||
              _endsName(bareLast, here));
      final startsFood = _startsFood(here);
      final salt =
          RunTogetherSigns.saltAnd.hasMatch(here) &&
              !RunTogetherSigns.describes.hasMatch(last) &&
              !RunTogetherSigns.saltKinds.contains(last) ||
          RunTogetherSigns.saltAlone.hasMatch(here) &&
              (english ? over : !RunTogetherSigns.describes.hasMatch(last)) &&
              !RunTogetherSigns.saltKinds.contains(last);
      if (salt && (hasFood || RegExp(r'\d').hasMatch(row))) {
        cuts.add(i);
      } else if (gap && upper && (hasFood || RegExp(r'\d').hasMatch(row))) {
        cuts.add(i);
      } else if (gap && done && startsFood) {
        cuts.add(i);
      } else if (upper &&
          hasFood &&
          (!_upper(lastRaw) || lastRaw.endsWith(')'))) {
        // "Zeta Extra jungfruolivolja Classico" ends in a brand's word.
        final next = _words(here, 4).split(' ');
        if (PostFoodWords.foodsIn(next.join(' ')).isNotEmpty &&
            !(next.length > 1 &&
                !PostFoodWords.isFood(next[0].toLowerCase()) &&
                RunTogetherSigns.alone.contains(next[1].toLowerCase()))) {
          cuts.add(i);
        }
      } else if (hasFood &&
          (over && RunTogetherSigns.lead.hasMatch(here) ||
              done && startsFood)) {
        cuts.add(i);
      }
    }
    final at = cuts.toList()..sort();
    final rows = [
      for (var i = 0; i < at.length; i++)
        _clean(
              list.substring(
                at[i],
                i + 1 < at.length ? at[i + 1] : list.length,
              ),
            )
            .replaceFirst(RunTogetherSigns.signOf(r'^[•*▪●✔-]\s*'), '')
            .replaceFirst(RunTogetherSigns.signOf(r'\s+[.•*-]$'), '')
            .trim(),
    ].where((r) => r.isNotEmpty).toList();
    return (rows: rows, bulleted: bulleted);
  }

  static String _words(String s, int n) {
    final out = <String>[];
    for (final w in s.split(' ')) {
      if (w.startsWith(RunTogetherSigns.gap) || RegExp(r'^\d').hasMatch(w)) {
        break;
      }
      out.add(w);
      if (out.length == n) break;
    }
    return out.join(' ');
  }

  static RegExpMatch? _caps(String list, String here) {
    final letters = list.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
    final upper = letters.replaceAll(RegExp(r'[^\p{Lu}]', unicode: true), '');
    if (upper.length * 2 > letters.length) return null;
    return RunTogetherSigns.capsHeading.firstMatch(here);
  }

  static bool _whole(String row, String next) {
    if (RunTogetherSigns.forServing.firstMatch('$row ')?.end == row.length) {
      return true;
    }
    if (!_upper(row) || row.split(' ').length > 4) return false;
    final m =
        RunTogetherSigns.knownHeading.firstMatch('$row $next') ??
        RunTogetherSigns.capsHeading.firstMatch('$row $next');
    return m != null && m.end == row.length;
  }

  /// "1 onion, chopped": what is done to a counted food, after a comma.
  static bool _endsPrepared(String row, String last) =>
      row.contains(',') &&
      RunTogetherSigns.amount.hasMatch(row) &&
      RunTogetherSigns.prepared.hasMatch(last) &&
      RunTogetherSigns.adverb.hasMatch(row);

  /// English writes one food in several words, but not after these.
  static bool _endsName(String last, String here) =>
      RunTogetherSigns.nameEnds.contains(last) &&
      !RunTogetherSigns.goesOn.hasMatch(here);

  /// Whether [row] can be over: it ends in its food, in what is done to it, in
  /// a parenthesis, or in what it is for.
  static bool _finished(String row, String last) {
    if (RunTogetherSigns.purpose.hasMatch(row)) return true;
    if (last.endsWith(')')) {
      return PostFoodWords.foodsIn(
        row.replaceAll(RegExp(r'\([^)]*\)'), ' '),
      ).isNotEmpty;
    }
    if (_endsPrepared(row, last)) return true;
    if (RunTogetherSigns.describes.hasMatch(last)) return false;
    final words = PostFoodWords.wordsOf(row);
    final own = PostFoodWords.foodsAt(words);
    return own.isNotEmpty &&
        own.last.at + own.last.food.split(' ').length == words.length;
  }

  /// "persilja", "riven muskotnöt": a food, or a describing word and a food.
  static bool _startsFood(String here) {
    final words = _words(here, 4).split(' ');
    if (words.isEmpty || words.first.isEmpty) return false;
    final next = PostFoodWords.foodsAt(PostFoodWords.wordsOf(words.join(' ')));
    if (next.isEmpty) return false;
    if (next.first.at == 0) return true;
    return next.first.at == 1 &&
        RunTogetherSigns.describes.hasMatch(words.first.toLowerCase());
  }

  static bool isHeading(String r) =>
      r.endsWith(':') ||
      RunTogetherSigns.capsHeading.firstMatch('$r ')?.end == r.length ||
      RunTogetherSigns.knownHeading.firstMatch('$r 1')?.end == r.length;
}
