import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_on_headings.dart';
import 'package:butlery/services/import/post_text/run_on_listed_rows.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/services/import/post_text/run_together_splitter.dart';
import 'package:butlery/services/import/post_text/run_together_text.dart';

/// Gives a pasted recipe its line breaks back where a list stands on one line
/// with its heading, its title or its method.
///
/// The text parser reads one row per line, so such a line lost most of its
/// foods, and a food that is not in the list is never read for allergens. The
/// line is cut only at signs the writer put there: headings, tabs, bullets,
/// numbers, emoji, slashes, dashes and commas. A list without any is cut by
/// [RunTogetherText], and when that is in doubt it stays as it was written.
abstract final class RunOnRecipeText {
  /// [text] with its lines broken, and what [RunOnListedRows] says of the list
  /// in them.
  static ({
    String text,
    List<String> rows,
    List<String> over,
    List<String> refused,
  })
  split(String text, {bool keepsRefused = false}) {
    final written = text.replaceAll(_oddBreak, '\n').split('\n');
    final first = written.indexWhere((l) => l.trim().isNotEmpty);
    final alone = written.where((l) => l.trim().isNotEmpty).length == 1;
    final lines = <String>[];
    final listed = RunOnListedRows(keepsRefused: keepsRefused);
    for (var i = 0; i < written.length; i++) {
      final cells = i == first
          ? _titleAndCells(written[i])
          : _cells(written[i]);
      final broken = [
        for (var c = 0; c < cells.length; c++)
          ..._linesOf(
            cells[c],
            isFirst: i == first && c == 0,
            isAlone: alone && cells.length == 1,
          ),
      ];
      lines.addAll(broken);
      listed.add(
        written[i],
        broken,
        isFirst: i == first,
        isMarked:
            cells.length > 1 ||
            _cutAt(written[i], RunOnHeadings.hardSeparator).length > 2,
      );
    }
    return (
      text: lines.join('\n'),
      rows: listed.rows,
      over: listed.over,
      refused: listed.refused,
    );
  }

  static final _oddBreak = RegExp('\r\n?|[\u2028\u2029\u0085\v]');

  static RegExp _re(String s, {bool cs = false}) =>
      RunTogetherSigns.signOf(s, cs: cs);

  static final _keycap = RegExp('([0-9])\uFE0F?\u20E3');

  static List<String> _linesOf(
    String raw, {
    required bool isFirst,
    required bool isAlone,
  }) {
    if (raw.trim().isEmpty || raw.length > RunTogetherSigns.maxLength) {
      return [raw];
    }
    final line = raw.replaceAllMapped(_keycap, (m) => ' ${m[1]}. ').trim();
    final heads = RunOnHeadings.of(line);
    if (heads.isEmpty) return _unheaded(raw, isFirst: isFirst, alone: isAlone);

    final out = <String>[];
    final before = line.substring(0, heads.first.start).trim();
    if (heads.first.method) {
      // "Skär sig såsen gör så här: ..." is a sentence and no list.
      if (before.isEmpty) return [raw];
      if (!RunOnHeadings.mayBeList(before)) return [raw];
      out.addAll(_titleAndList(before, isFirst: isFirst));
    } else if (before.isNotEmpty) {
      out.addAll(_titleFirst(before, isFirst: isFirst));
    }
    for (var i = 0; i < heads.length; i++) {
      final head = heads[i];
      final body = line
          .substring(
            head.end,
            i + 1 < heads.length ? heads[i + 1].start : line.length,
          )
          .trim();
      final name = line.substring(head.start, head.end).trim();
      if (name.isNotEmpty) out.add(name);
      if (body.isEmpty) continue;
      out.addAll(head.method ? _steps(body) : _rows(body));
    }
    return out;
  }

  /// Whether [line] gives several amounts and names a food that none of the
  /// [read] rows has.
  static bool listsMoreThan(String line, Iterable<String> read) =>
      RunOnHeadings.anyAmount.allMatches(line).length > 1 &&
      RunOnListedRows.namesMoreThan(line, read);

  /// A line with no heading on it: the title and the rows with bullets between
  /// them, or a whole recipe in one breath.
  static List<String> _unheaded(
    String raw, {
    required bool isFirst,
    required bool alone,
  }) {
    final line = raw.trim();
    final cut = _cutAt(line, RunOnHeadings.hardSeparator);
    final amounts = cut.where(_opensOnAmount).length;
    if (cut.length > 2 &&
        (amounts > 1 ||
            amounts > 0 && cut.where(PostFoodWords.namesFood).length > 1)) {
      return isFirst ? _titleAndList(line, isFirst: true) : _rows(line);
    }
    // "3 ägg Vispa ihop allt.": the last row and the first step.
    if (!alone) {
      return _opensOnRow(line.replaceFirst(_leadingMark, ''))
          ? _rowAndStep(line) ?? [raw]
          : [raw];
    }
    return _sureSplit(line) ?? [raw];
  }

  /// [RunTogetherText]'s lines, or null when it is in doubt. It keeps only the
  /// title of what stands over the list, so the rest is put back here, and an
  /// amount of food up there means that the list began earlier.
  static List<String>? _sureSplit(String text) {
    final split = RunTogetherText.of(text)?.text.split('\n');
    if (split == null) return null;
    final parts = RunTogetherSplitter.split(text);
    final over = parts.before;
    if (_holdsRow(over) || _opensOnRow(parts.steps)) return null;
    if (RunOnListedRows.movesAnAmount(split)) return null;
    final title = split.first.trim();
    final talk = over.startsWith(title)
        ? over.substring(title.length).replaceFirst(_endingHead, '').trim()
        : '';
    return [title, if (_letters.hasMatch(talk)) talk, ...split.skip(1)];
  }

  static const _listLine = 'Ingredienser:';

  /// What stands before the first sign of a list with no heading, with the
  /// list's heading put in. "Pannkakor 3 ägg" is a title and a row, "Mandel
  /// 50 g" is one thing.
  static List<String> _overList(String over) {
    for (final word in RunTogetherSigns.wordStart.allMatches(over)) {
      final rest = over.substring(word.start);
      final title = over.substring(0, word.start).trim();
      if (title.isNotEmpty && _opensOnAmount(rest) && _namesWhat(rest)) {
        return [..._titleFirst(title, isFirst: true), _listLine, rest];
      }
    }
    return [..._titleFirst(over, isFirst: true), _listLine];
  }

  /// Whether the amount [row] opens on is an amount of something.
  static bool _namesWhat(String row) {
    final amount = RunTogetherSigns.amount.firstMatch(row)!;
    final what = row.substring(amount.end).trim();
    return amount[1] == null
        ? BareFoodRow.matches(row)
        : _letters.hasMatch(what) &&
              (PostFoodWords.namesFood(what) ||
                  !RunTogetherSigns.prepared.hasMatch(what));
  }

  static final _letters = _re(r'\p{L}{2}');
  static final _endingHead = _re(
    '${RunOnHeadings.listWord}\\s*(?:\\([^)]*\\)\\s*)?:?\\s*\$',
  );
  static const _nearAmount = 30;

  static bool _holdsRow(String text) => RunTogetherSigns.wordStart
      .allMatches(text)
      .any((m) => _opensOnRow(text.substring(m.start)));

  /// Whether [text] opens on an amount with a food close after it.
  static bool _opensOnRow(String text) {
    final amount = RunTogetherSigns.amount.firstMatch(text);
    if (amount == null) return false;
    final after = text.substring(amount.end);
    // "1. Vispa ihop äggen" is a step.
    if (after.startsWith('.') || after.startsWith(')')) return false;
    return PostFoodWords.namesFood(
      after.length > _nearAmount ? after.substring(0, _nearAmount) : after,
    );
  }

  static List<String> _titleAndList(String text, {required bool isFirst}) {
    if (!isFirst) return _rows(text);
    final marks = _cutAt(text, RunOnHeadings.hardSeparator);
    if (marks.length > 2) {
      return RunOnHeadings.hardMarks.matchAsPrefix(text).isFound ||
              _opensOnAmount(marks.first)
          ? [_listLine, ..._rows(text)]
          : [
              ..._overList(marks.first),
              ..._rows(text.substring(text.indexOf(RunOnHeadings.hardMarks))),
            ];
    }
    final sure = _sureSplit(text);
    if (sure != null) return sure;
    final amount = RunOnHeadings.anyAmount.firstMatch(text);
    final title = amount == null ? '' : text.substring(0, amount.start).trim();
    // A food over the first amount may be a row, so it stays with the list.
    if (title.isEmpty || PostFoodWords.namesFood(title)) {
      return [_listLine, ..._rows(text)];
    }
    return [title, _listLine, ..._rows(text.substring(amount!.start))];
  }

  /// The title is the first line, so talk after it goes on the next.
  static List<String> _titleFirst(String text, {required bool isFirst}) {
    if (!isFirst) return [text];
    final end = RunOnListedRows.sentenceEnd.firstMatch(text);
    return end == null
        ? [text]
        : [text.substring(0, end.start), text.substring(end.end)];
  }

  /// Not the "1." of "1.5 dl".
  static final _number = _re(r'(?<=^|\s)(\d{1,2})[.)](?!\d)\s*(?=\S)');
  static final _stepWord = _re(r'(?<=\s)(?=(?:Steg|Step) \d)', cs: true);

  static List<String> _steps(String text) {
    final numbered = _cutAtNumbers(text, keep: true);
    if (numbered.length > 1) return numbered;
    final named = text.split(_stepWord);
    if (named.length > 1) return [for (final s in named) s.trim()];
    final marked = _cutAt(text, RunOnHeadings.hardSeparator);
    return marked.length > 2 ? marked : [text];
  }

  /// [text] cut before 1, 2, 3 and on. A number out of turn is an amount.
  static List<String> _cutAtNumbers(String text, {bool keep = false}) {
    final hidden = _withoutParentheses(text);
    final at = <(int, int)>[];
    for (final m in _number.allMatches(hidden)) {
      if (int.parse(m[1]!) == at.length + 1) at.add((m.start, m.end));
    }
    if (at.length < 2) return [text];
    return [
      text.substring(0, at.first.$1).trim(),
      for (var i = 0; i < at.length; i++)
        text
            .substring(
              keep ? at[i].$1 : at[i].$2,
              i + 1 < at.length ? at[i + 1].$1 : text.length,
            )
            .trim(),
    ].where((p) => p.isNotEmpty).toList();
  }

  static List<String> _rows(String text) {
    final portions = RunTogetherSigns.portions.stringMatch(text).orEmpty();
    if (portions.trim().isNotEmpty) {
      return [portions.trim(), ..._rows(text.substring(portions.length))];
    }
    if (text.trim().isEmpty) return const [];
    final pieces = _piecesOf(text);
    if (pieces.length == 1) {
      final sure = _sureSplit('Ingredienser: $text');
      if (sure == null) return _parted(text);
      return sure.sublist(sure.indexOf(_listLine) + 1);
    }
    return [for (final piece in pieces) ..._parted(piece).map(_withoutStop)];
  }

  /// "3 ägg, 2 msk smör. Gör så här": the list's full stop, which would make a
  /// sentence of its last row.
  static String _withoutStop(String row) =>
      _opensOnAmount(row) && row.indexOf('.') == row.length - 1
      ? row.substring(0, row.length - 1)
      : row;

  static List<String> _piecesOf(String text) {
    final hard = _cutAt(text, RunOnHeadings.hardSeparator);
    if (hard.length > 2 ||
        hard.length == 2 && RunOnHeadings.hardMarks.isFirstIn(text)) {
      return _withLoneAmounts(hard);
    }
    final numbered = _cutAtNumbers(text);
    if (numbered.length > 2) return numbered;
    final byEmoji = _cutAt(text, RunOnHeadings.emojiSeparator);
    if (byEmoji.length > 2 &&
        (byEmoji.where(_opensOnAmount).length > 2 || _areShort(byEmoji)) &&
        !byEmoji.any(_isAmountOnly)) {
      return byEmoji;
    }
    for (final sign in RunOnHeadings.softSeparators) {
      final pieces = _cutAt(text, sign);
      if (pieces.where(_opensOnAmount).length < 3 &&
          !(pieces.length > 2 &&
              (sign.matchAsPrefix(text).isFound ||
                  RunOnHeadings.onlyParts(sign) && _areShort(pieces) ||
                  sign != RunOnHeadings.comma && _areRows(pieces)))) {
        continue;
      }
      if (pieces.any(_isAmountOnly)) continue;
      return sign == RunOnHeadings.comma
          ? [for (final p in pieces) ...withoutTail(p)]
          : pieces;
    }
    return [text];
  }

  /// "3 dl mjölk - Mandel 50 g - fetaost": rows with the amount on either side.
  static bool _areRows(List<String> pieces) =>
      pieces.every((p) => _opensOnAmount(p) || BareFoodRow.matches(p)) &&
      pieces.where((p) => !RunOnListedRows.isUnmeasured(p)).length > 1;

  static const _wordsInARow = 6;
  static bool _areShort(List<String> pieces) =>
      pieces.every((p) => p.split(' ').length <= _wordsInARow);

  /// "1 tsk socker, salt" in a list with commas between its rows is two rows;
  /// "1 lök, hackad" is one, and so is "2 dl grädde, helst vispgrädde".
  static List<String> withoutTail(String piece) {
    final rows = <String>[];
    for (final part in _cutAt(piece, _anyComma)) {
      final words = part.toLowerCase().split(' ');
      final goesOn =
          words.first == 'helst' ||
          RunTogetherSigns.joins.contains(words.first) ||
          words.length > _wordsInARow ||
          RunTogetherSigns.prepared.hasMatch(words.first) &&
              !PostFoodWords.namesFood(part);
      if (rows.isEmpty || !goesOn) {
        rows.add(part);
      } else {
        rows.last = '${rows.last}, $part';
      }
    }
    return rows;
  }

  static final _anyComma = RegExp(r'\s*,\s+');

  /// [text] cut where [sign] stands outside a parenthesis.
  static List<String> _cutAt(String text, RegExp sign) {
    final hidden = _withoutParentheses(text);
    final out = <String>[];
    var from = 0;
    for (final m in sign.allMatches(hidden)) {
      out.add(text.substring(from, m.start).trim());
      from = m.end;
    }
    out.add(text.substring(from).trim());
    return out.where((p) => p.isNotEmpty).toList();
  }

  static final _parenthesis = RegExp(r'\([^()]*\)');

  static String _withoutParentheses(String text) =>
      text.replaceAllMapped(_parenthesis, (m) => '_' * m[0]!.length);

  static bool _opensOnAmount(String piece) =>
      RunTogetherSigns.amount.hasMatch(piece) && !_isAmountOnly(piece);

  static bool _isAmountOnly(String piece) {
    final amount = RunTogetherSigns.amount.firstMatch(piece);
    return amount != null && amount.end == piece.length;
  }

  /// "• 2 • tomater": the amount and its food, parted by a stray bullet.
  static List<String> _withLoneAmounts(List<String> pieces) {
    final out = <String>[];
    var amount = '';
    for (final piece in pieces) {
      if (_isAmountOnly(piece)) {
        amount = '$amount $piece';
        continue;
      }
      out.add('$amount $piece'.trim());
      amount = '';
    }
    if (amount.isNotEmpty) out.add(amount.trim());
    return out;
  }

  static final _partHeading = _re(
    r'(?<=^|\s)(?:(?:Till|För|For)\s+(?:the\s+)?)?\p{Lu}[\p{L}-]*(?:\s+\p{Ll}[\p{L}-]*){0,2}\s*:(?=\s|$)',
    cs: true,
  );

  static final _time = _re(r'^(?:ca\.?\s*)?\d+[\d\s–-]*(?:min|tim|h)');

  /// [piece] with the heading of the next part ("3 ägg Sås:") and the first
  /// step ("smör Vispa ihop allt.") on lines of their own.
  static List<String> _parted(String piece) {
    final heading = _partHeading.firstMatch(piece);
    if (heading != null) {
      final above = piece.substring(0, heading.start).trim();
      final below = piece.substring(heading.end).trim();
      final own = piece.substring(heading.start, heading.end).trim();
      if (_time.hasMatch(below)) {
        return [if (above.isNotEmpty) ..._parted(above), '$own $below'];
      }
      // "Mjölk: 2 dl" is one row.
      if (below.isEmpty ||
          _opensOnAmount(below) &&
              !RunOnListedRows.movesAnAmount([own, below])) {
        return [
          if (above.isNotEmpty) ..._parted(above),
          own,
          if (below.isNotEmpty) ..._rows(below),
        ];
      }
    }
    return _rowAndStep(piece) ?? [piece];
  }

  static List<String>? _rowAndStep(String piece) {
    for (final verb in RunTogetherSigns.stepVerb.allMatches(piece)) {
      final row = piece.substring(0, verb.start).trim();
      final last = row.split(' ').last;
      // "2 dl Cream cheese", "Philadelphia Cream Cheese": a name.
      if (!_letters.hasMatch(row) ||
          RunOnHeadings.opensUpper.hasMatch(last) ||
          _isAmountOnly(row) ||
          RunTogetherSigns.joins.contains(last.toLowerCase())) {
        continue;
      }
      return [row, piece.substring(verb.start).trim()];
    }
    return null;
  }

  static List<String> _titleAndCells(String line) {
    final cells = _cells(line);
    return cells.length > 1 &&
            _opensOnAmount(cells[1]) &&
            !_opensOnAmount(cells.first) &&
            RunOnHeadings.of(cells.first).isEmpty
        ? [..._overList(cells.first), ...cells.skip(1)]
        : cells;
  }

  /// The cells of a line whose rows are parted by tabs. A table keeps its
  /// lines, since there a cell holds only the amount.
  static List<String> _cells(String line) {
    if (!line.contains('\t') || line.length > RunTogetherSigns.maxLength * 4) {
      return [line];
    }
    // "Rätt Ingredienser: mandel" in one cell is three.
    var parted = line;
    for (final head in RunOnHeadings.of(line).reversed) {
      if (head.method) continue;
      parted =
          '${parted.substring(0, head.start)}\t'
          '${parted.substring(head.start, head.end)}\t'
          '${parted.substring(head.end)}';
    }
    final cells = [
      for (final c in parted.split(RegExp(r'\s*\t\s*')))
        if (c.trim().isNotEmpty) c.trim(),
    ];
    if (cells.length < 3 ||
        cells.any((c) => _isAmountOnly(c.replaceFirst(_leadingMark, '')))) {
      return [line];
    }
    final rows = cells
        .where((c) => _opensOnAmount(c.replaceFirst(_leadingMark, '')))
        .length;
    final headed = cells.any(
      (c) =>
          RunOnListedRows.wholeHead.hasMatch(c) ||
          RunOnListedRows.opensOnMethodHead(c),
    );
    final foods = cells.where(BareFoodRow.matches).length;
    return rows > 1 || rows > 0 && (headed || foods > 0) ? cells : [line];
  }

  static final _leadingMark = _re(
    '^(?:[${RunOnHeadings.hardMark}*·–-]|${RunOnHeadings.emojiMark})\uFE0F?\\s*',
  );
}

extension on Match? {
  bool get isFound => this != null;
}

extension on RegExp {
  bool isFirstIn(String text) => matchAsPrefix(text.trimLeft()) != null;
}
