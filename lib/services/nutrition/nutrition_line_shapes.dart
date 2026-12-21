import 'package:butlery/models/recipe/recipe_ingredient.dart';

/// The ways a recipe line is written that the nutrition reader rewrites before
/// it looks the food up: one amount for several names, a weight beside the
/// count, words that describe the food rather than name it. Split out of
/// `NutritionLineReader`, which keeps the line-by-line flow.
class NutritionLineShapes {
  NutritionLineShapes._();

  /// Text that makes an already structured line worth reading again.
  static final needsReading = RegExp(
    r'\sav varje$|-\s+eller\s|\bkopp\b|\b(knivsudd|aning)\b|kan (uteslutas|utelämnas)|av (god|bra|hög) kvalitet|\(\s*ca\.?\s*[\d.,]+\s*(g|kg)\s*\)|,\s*(ca\.?\s*)?[\d.,]+(\s*[–-]\s*[\d.,]+)?\s*g$|\b(krossad|krossade|torkad|torkade)\s+(röd\s+|röda\s+)?chili|\d\s*(dl|msk|tsk)?\s*\(\s*(ca\.?\s*)?[\d.,]+\s*(g|kg|dl|ml|cl)\s*\)\s+[a-zåäö]|styck\b|\soch\s+[\d½¼¾]|\b(färskpressad|färskpressat|siktat|siktad|finhackad|finhackat)\b',
    caseSensitive: false,
  );

  // "1/2 kopp mjölk och 1/2 kopp grädde": two amounts in one line. "1/2 stor
  // grön och 1/2 stor röd paprika" shares one name and is left whole.
  static final _andAmount = RegExp(
    r'^([\d½¼¾][\d½¼¾.,/ ]*\s*(?:dl|msk|tsk|krm|g|kg|ml|cl|l|kopp)\s+[a-zåäö]+(?:\s+[a-zåäö]+)?)\s+och\s+(?=[\d½¼¾])',
    caseSensitive: false,
  );
  // "svarta och gröna oliver, 50 g av varje": the amount is for each name.
  static final _ofEach = RegExp(
    r'^(.+?),\s*(?:ca\.?\s*)?([\d½¼¾][\d½¼¾.,/]*\s*[a-zåäö]*)\s+av varje$',
    caseSensitive: false,
  );
  // "svart- eller vitpeppar": the second word is the whole food.
  static final _hyphenOr = RegExp(
    r'(?<![\wåäöéèü])[a-zåäöéèü]+-\s+eller\s+(?=[\wåäöéèü])',
    caseSensitive: false,
  );
  static final _preparation = RegExp(
    r'^(?:färskpressad|färskpressat|siktat|siktad|finhackad|finhackat)\s+',
    caseSensitive: false,
  );
  static final _knifeTip = RegExp(
    r'^(?:([\d½¼¾.,/]+)\s+|en\s+)?(knivsudd|aning)\s+(.+)$',
    caseSensitive: false,
  );
  // A weight the recipe names for the can decides, not the table's can.
  static final _weightNote = RegExp(
    r'\(\s*(?:ca\.?\s*)?[\d.,]+\s*(?:g|kg)\b|,\s*[\d.,]+\s*(?:g|kg)\b',
    caseSensitive: false,
  );
  static const _canUnits = {'burk', 'burkar'};
  static final _lonelyAdjective = RegExp(
    r'^(?:färsk|färska|torkad|torkade|fryst|frysta|röd|röda|grön|gröna|gul|gula)$',
    caseSensitive: false,
  );
  // "1 nät blåmusslor (1 kg)": the net holds the weight it names.
  static final _netWeight = RegExp(
    r'^([\d½¼¾.,/]+)\s+nät\s+(.+?)\s*\(\s*([\d.,]+)\s*kg\s*\)?',
    caseSensitive: false,
  );
  // "20-24 kex, 225-250 g": a count with the weight of all of them after it.
  static final _countThenTotal = RegExp(
    r'^[\d½¼¾.,/]+(?:\s*[–-]\s*[\d½¼¾.,/]+)?\s+(?!(?:st|dl|msk|tsk|krm|g|kg|l|ml|cl|förp|burk|burkar|paket|pkt|påse|påsar|flaska|flaskor|nät|kopp|klyfta|klyftor|skiva|skivor|knippe|knippen|portion|portioner|kvist|kvistar|bit|bitar)(?![a-zåäö]))([a-zåäöéè][^,()]*?),\s*(?:ca\.?\s*)?([\d.,]+)(?:\s*[–-]\s*([\d.,]+))?\s*g\s*$',
    caseSensitive: false,
  );
  static final _driedChili = RegExp(
    r'^(?:(?:krossad|krossade|torkad|torkade)\s+)+(?:(?:röd|röda)\s+)?chili(?:peppar)?$',
    caseSensitive: false,
  );
  // "2 ägg som vispas sönder …": what is done to the food is not the food.
  static final _cookedInto = RegExp(
    r'\s+som\s+(?:vispas|vispats|ska|skall|har)\b.*$',
    caseSensitive: false,
  );
  // "2 färska gröna, milda chili": colour and strength before the food.
  static final _colourComma = RegExp(
    r'^(?:färska?\s+)?(grön\w*|röd\w*),\s*(?:milda\s+|starka\s+)?',
    caseSensitive: false,
  );
  static final _stalk = RegExp(r'^stånd\s+', caseSensitive: false);
  static final _stock = RegExp(r'^spad(\s|$)', caseSensitive: false);
  static final _canNote = RegExp(
    r'\s*\(\s*kan (?:uteslutas|utelämnas)\s*\)?',
    caseSensitive: false,
  );
  // "400 g fast tofu (kan bytas ut mot tempeh eller valfritt vegokött)": a
  // substitute is a second food only to a reader that splits at "eller".
  static final _substituteNote = RegExp(
    r'\s*\(\s*kan\s+(?:bytas\s+ut|ersättas)\b[^)]*\)?',
    caseSensitive: false,
  );
  // "1 hel vitlök delad på mitten": how the food is cut is not its name.
  static final _cutNote = RegExp(
    r'\s+(?:delad|delade|halverad|halverade)\s+(?:på\s+(?:mitten|längden)|i\s+halvor)\b',
    caseSensitive: false,
  );
  static final _qualityNote = RegExp(
    r'\s+av (?:god|bra|hög) kvalitet\b',
    caseSensitive: false,
  );
  // "1/2 dl (50 g) Kesella": the weight in the brackets is the amount.
  static final _amountThenParen = RegExp(
    r'^[\d½¼¾][\d½¼¾.,/ ]*\s*(?:dl|msk|tsk|krm|st)?\s*\(\s*(?:ca\.?\s*)?([\d.,]+)\s*(g|kg|dl|ml|cl)\s*\)\s+(?=[a-zåäö])',
    caseSensitive: false,
  );
  // "3 korvar, 80 g styck", "4 skivor ryggbiff, 150 g/st": a weight for each
  // piece, the piece unit ("skivor") allowed in front of the name.
  static final _perPiece = RegExp(
    r'^([\d½¼¾.,/]+)\s+(?:(?:st|stycken|skiva|skivor|bit|bitar)\s+)?(?!(?:st|dl|msk|tsk|krm|g|kg|l|ml|cl|förp|burk|burkar|paket|pkt|påse|påsar|flaska|flaskor|nät|kopp|klyfta|klyftor|skiva|skivor|knippe|knippen|portion|portioner|kvist|kvistar|bit|bitar)(?![a-zåäö]))(.+?)(?:,\s*|\s+\()(?:ca\.?\s*)?([\d.,]+)\s*(g|gram|ml)\s*(?:styck\b|/\s*(?:st|styck|stycke|skiva|bit)\b|per\s+(?:st|styck|stycke|skiva|bit)\b)',
    caseSensitive: false,
  );
  // "2 stora filéer (ca 600 g)": the weight is for the whole amount.
  static final _totalParen = RegExp(
    r'^([\d½¼¾.,/]+)\s+(?!(?:st|dl|msk|tsk|krm|g|kg|l|ml|cl|förp|burk|burkar|paket|pkt|påse|påsar|flaska|flaskor|nät|kopp|klyfta|klyftor|skiva|skivor|knippe|knippen|portion|portioner|kvist|kvistar|bit|bitar)(?![a-zåäö]))((?:[a-zåäöéè]+\s+)?[a-zåäöéè]+)\s*\(\s*ca\.?\s*([\d.,]+)\s*(g|kg)\s*\)?',
    caseSensitive: false,
  );

  static String _gramUnit(String unit) {
    final u = unit.toLowerCase();
    return u == 'gram' ? 'g' : u;
  }

  /// Lines that hold several amounts or names become `a + b`, and a
  /// hyphenated first alternative is dropped.
  static String rewrite(String s) =>
      _spreadOfEach(
            s,
          )
          .replaceAll(_hyphenOr, '')
          .replaceFirstMapped(_andAmount, (m) => '${m[1]} + ');

  /// "valfritt vegokött" in a bracket is the substitute, not a sign that the
  /// row itself is optional.
  static String dropSubstitute(String s) => s.replaceAll(_substituteNote, '');

  static String cleanNotes(String t) => t
      .replaceAll(_canNote, '')
      .replaceAll(_qualityNote, '')
      .replaceAll(_cutNote, '');

  /// A line whose amount is given in a shape the shared parser misses, or
  /// null when the line is not one of them.
  static RecipeIngredient? amountShape(String t, String text) {
    final tip = _knifeTip.firstMatch(t);
    if (tip != null) {
      final count = tip.group(1) == null ? 1.0 : number(tip.group(1)!);
      return make(
        tip.group(3)!.trim(),
        text,
        count ?? 1,
        tip.group(2)!.toLowerCase() == 'aning' ? 'aning' : 'nypa',
      );
    }
    final counted = _countThenTotal.firstMatch(t);
    if (counted != null) {
      final lo = number(counted.group(2)!);
      final hi = counted.group(3) == null ? lo : number(counted.group(3)!);
      if (lo != null && hi != null) {
        return make(counted.group(1)!.trim(), text, (lo + hi) / 2, 'g');
      }
    }
    final piece = _perPiece.firstMatch(t);
    if (piece != null) {
      final count = number(piece.group(1)!);
      final per = number(piece.group(3)!);
      if (count != null && per != null) {
        return make(
          piece.group(2)!.trim(),
          text,
          count * per,
          _gramUnit(piece.group(4)!),
        );
      }
    }
    final total = _totalParen.firstMatch(t);
    if (total != null) {
      final grams = number(total.group(3)!);
      if (grams != null) {
        final kg = total.group(4)!.toLowerCase() == 'kg';
        return make(
          total.group(2)!.trim(),
          text,
          kg ? grams * 1000 : grams,
          'g',
        );
      }
    }
    final net = _netWeight.firstMatch(t);
    if (net != null) {
      final kg = number(net.group(3)!);
      final count = number(net.group(1)!);
      if (kg != null && count != null) {
        return make(net.group(2)!.trim(), text, count * kg * 1000, 'g');
      }
    }
    return null;
  }

  /// "1/2 dl (50 g) kvarg" reads as "50 g kvarg".
  static String amountFromParen(String t) {
    final m = _amountThenParen.firstMatch(t);
    if (m == null) return t;
    return '${m.group(1)} ${m.group(2)} ${t.substring(m.end)}';
  }

  /// "färsk eller torkad timjan": an adjective alone takes the noun of the
  /// alternative after it.
  static RecipeIngredient borrowNoun(RecipeIngredient d, String next) {
    if (!_lonelyAdjective.hasMatch(d.name)) return d;
    final noun = next.trim().split(RegExp(r'\s+')).last;
    return RecipeIngredient(
      name: '${d.name} $noun',
      raw: d.raw,
      amount: d.amount,
      unit: d.unit,
    );
  }

  /// The food's name and amount once the line is read: preparation words and
  /// descriptions dropped, a cup as 1.5 dl, a can without a weight as the
  /// canned food.
  static RecipeIngredient finish(RecipeIngredient d, String text) {
    var name = d.name
        .replaceFirst(_preparation, '')
        .replaceFirst(_cookedInto, '')
        .replaceFirstMapped(_colourComma, (m) => '${m[1]} ');
    if (_driedChili.hasMatch(name)) name = 'chiliflakes';
    if (name.startsWith(_stalk)) name = name.replaceFirst(_stalk, '');
    if (name.startsWith(_stock)) name = 'spad';
    var amount = d.amount;
    var unit = d.unit;
    // A cup in a Swedish recipe is a coffee cup, 1.5 dl (Malin 2026-12-16).
    if (amount != null && unit?.toLowerCase() == 'kopp') {
      amount = amount * 1.5;
      unit = 'dl';
    }
    final canned =
        amount != null &&
        unit != null &&
        _canUnits.contains(unit.toLowerCase()) &&
        !name.contains(' på burk') &&
        !_weightNote.hasMatch(text);
    if (name == d.name && amount == d.amount && !canned) return d;
    return RecipeIngredient(
      name: canned ? '$name på burk' : name,
      raw: d.raw,
      amount: amount,
      unit: unit,
    );
  }

  static String _spreadOfEach(String s) {
    final m = _ofEach.firstMatch(s);
    if (m == null) return s;
    final names = m.group(1)!.split(RegExp(r'\s+och\s+'));
    if (names.length < 2) return s;
    // "svarta och gröna oliver": the noun is written once, at the end.
    final words = names.last.trim().split(RegExp(r'\s+'));
    final first = names.first.trim().split(RegExp(r'\s+'));
    if (first.length == 1 && words.length > 1) {
      names[0] = '${names.first.trim()} ${words.last}';
    }
    final amount = m.group(2)!.trim();
    return names.map((n) => '$amount ${n.trim()}').join(' + ');
  }

  static RecipeIngredient make(
    String name,
    String raw,
    num amount,
    String unit,
  ) => RecipeIngredient(name: name, raw: raw, amount: amount, unit: unit);

  static double? number(String text) {
    var t = text.trim();
    const fractions = {'½': 0.5, '¼': 0.25, '¾': 0.75};
    var extra = 0.0;
    for (final e in fractions.entries) {
      if (t.contains(e.key)) {
        extra = e.value;
        t = t.replaceAll(e.key, '');
      }
    }
    if (t.isEmpty) return extra == 0 ? null : extra;
    final slash = RegExp(r'^(\d+)\s*/\s*(\d+)$').firstMatch(t);
    if (slash != null) {
      final d = double.parse(slash.group(2)!);
      return d == 0 ? null : double.parse(slash.group(1)!) / d + extra;
    }
    final base = double.tryParse(t.replaceAll(',', '.'));
    return base == null ? null : base + extra;
  }
}
