import 'package:butlery/services/nutrition/nutrition_line_state.dart';
import 'package:butlery/services/nutrition/nutrition_summary.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

/// Rows that sit in a bath the food is taken out of: the frying fat the food
/// soaks up, and the brine a pickle lies in. Neither is eaten whole and
/// neither amount is stated, so each is an estimate (Malin 20 Dec), applied
/// to the lines after they are read and only where the recipe shape is clear.
class NutritionBaths {
  NutritionBaths._();

  /// Fat taken up per gram of food put in the fat, from Livsmedelsverket's
  /// analysed fried foods: plain (chips, vegetables) and breaded, in batter
  /// or dough.
  static const double plainFatShare = 0.07;
  static const double breadedFatShare = 0.10;

  /// The fried food has to be at least this share of what is eaten outside
  /// the serving sections, or the recipe stays hidden: a pasta dish with a
  /// few fried capers would otherwise get the whole dish's share.
  static const double minFriedShare = 0.5;

  /// Less vinegar than this in a section is a dressing or a sauce, not a
  /// brine; the same weight [NutritionSummary.minBrineGrams] hides at.
  static const double minBrineVinegarGrams = NutritionSummary.minBrineGrams;

  /// [lines] with the bath lines turned into their estimated share; [sections]
  /// is each line's recipe section, aligned with [lines].
  static List<NutritionLine> apply(
    List<NutritionLine> lines,
    List<String?> sections,
    NutritionTable table,
  ) {
    final fried = _frying(lines, sections, table);
    return _brine(fried, sections);
  }

  static bool _isBath(NutritionLine l) =>
      l.status == NutritionLineStatus.notIncluded &&
      NutritionLineState.isDeepFrying(l.text.isEmpty ? l.name : l.text);

  static List<NutritionLine> _frying(
    List<NutritionLine> lines,
    List<String?> sections,
    NutritionTable table,
  ) {
    final bathIdx = [
      for (var i = 0; i < lines.length; i++)
        if (_isBath(lines[i])) i,
    ];
    if (bathIdx.isEmpty) return lines;
    var eaten = 0.0;
    var friedGrams = 0.0;
    var breaded = false;
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (!l.isCounted || _served(sections[i])) continue;
      final g = l.grams ?? 0;
      eaten += g;
      final food = l.food!.name.toLowerCase();
      final name = l.name.toLowerCase();
      if (_notFried.hasMatch(food) || _notFried.hasMatch(name)) continue;
      friedGrams += g;
      if (_breading.hasMatch(name) || _breading.hasMatch(food)) breaded = true;
    }
    if (eaten <= 0 || friedGrams < minFriedShare * eaten) return lines;
    final oilId = (table.curated('rapsolja') ?? table.curated('olja'))?.foodId;
    final oil = oilId == null ? null : table.food(oilId);
    if (oil == null) return lines;
    var absorbed = friedGrams * (breaded ? breadedFatShare : plainFatShare);
    final cap = _bathGrams(lines[bathIdx.first].text);
    if (cap != null && cap < absorbed) absorbed = cap;
    final out = [...lines];
    out[bathIdx.first] = NutritionLine(
      name: lines[bathIdx.first].name,
      storageKey: lines[bathIdx.first].storageKey,
      food: oil,
      grams: absorbed,
      status: NutritionLineStatus.counted,
      relative: true,
      text: lines[bathIdx.first].text,
    );
    for (final i in bathIdx.skip(1)) {
      out[i] = NutritionLine(
        name: lines[i].name,
        storageKey: lines[i].storageKey,
        status: NutritionLineStatus.skipped,
        text: lines[i].text,
      );
    }
    return out;
  }

  // Foods cooked in water or served beside the fried food: never in the fat.
  static final _notFried = RegExp(
    r'^(?:pasta|spaghetti|makaroner|ris(?![a-zåäö])|nudlar|couscous|bulgur'
    r'|quinoa|majonnäs|ketchup|senap|crème|gurka|citron|sallad|vatten'
    r'|buljong)',
  );
  static final _breading = RegExp(
    r'ströbröd|panko|paner|smet|tempura|mjöl(?![a-zåäö])',
  );
  static const _servedSections = {
    'servering',
    'garnering',
    'dekoration',
    'tillbehör',
    'sås',
    'dressing',
    'dip',
  };

  static bool _served(String? section) =>
      section != null &&
      _servedSections.contains(
        section
            .toLowerCase()
            .replaceAll(':', '')
            .replaceFirst('till ', '')
            .trim(),
      );

  static final _bathAmount = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(kg|g|liter|l|dl|cl|msk)(?![a-zåäö])',
    caseSensitive: false,
  );

  // Oil weighs about 0.92 g per ml.
  static double? _bathGrams(String text) {
    final m = _bathAmount.firstMatch(text);
    if (m == null) return null;
    final n = double.tryParse(m.group(1)!.replaceAll(',', '.'));
    if (n == null) return null;
    switch (m.group(2)!.toLowerCase()) {
      case 'kg':
        return n * 1000;
      case 'g':
        return n;
      case 'l':
      case 'liter':
        return n * 920;
      case 'dl':
        return n * 92;
      case 'cl':
        return n * 9.2;
      default:
        return n * 14;
    }
  }

  // The brine's parts: vinegar, and what is poured with it in the section.
  static final _vinegar = RegExp(r'^(?:ättiksprit|ättika|vinäger)(?![a-zåäö])');
  static final _inBrine = RegExp(
    r'^(?:ättiksprit|ättika|vinäger|socker|vatten|salt)(?![a-zåäö])',
  );

  /// A brine (vinegar and water, with the sugar and salt of the section) is
  /// poured over food and most of it stays in the jar: sugar spreads until
  /// the food and the brine are equally sweet, so the food ends up with its
  /// share of the brine by weight (checked against Livsmedelsverket's
  /// analysed pickled herring, an estimate that leans high for a quick pickle
  /// and low for a sauce, so a section with less vinegar than a brine holds,
  /// or one served beside the dish, is left as written).
  static List<NutritionLine> _brine(
    List<NutritionLine> lines,
    List<String?> sections,
  ) {
    final out = [...lines];
    final handled = <String?>{};
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (!l.isCounted || l.food == null) continue;
      if (!_vinegar.hasMatch(l.food!.name.toLowerCase())) continue;
      final section = sections[i];
      if (!handled.add(section)) continue;
      if (_served(section)) continue;
      final brine = <int>[];
      var vinegar = 0.0;
      var hasWater = false;
      var food = 0.0;
      var brineGrams = 0.0;
      for (var j = 0; j < lines.length; j++) {
        final m = lines[j];
        if (sections[j] != section || !m.isCounted || m.food == null) continue;
        final name = m.food!.name.toLowerCase();
        if (_inBrine.hasMatch(name)) {
          brine.add(j);
          brineGrams += m.grams ?? 0;
          if (_vinegar.hasMatch(name)) vinegar += m.grams ?? 0;
          if (name.startsWith('vatten')) hasWater = true;
        } else {
          food += m.grams ?? 0;
        }
      }
      if (!hasWater || vinegar < minBrineVinegarGrams || food <= 0) continue;
      final share = food / (food + brineGrams);
      for (final j in brine) {
        final m = lines[j];
        out[j] = NutritionLine(
          name: m.name,
          storageKey: m.storageKey,
          food: m.food,
          grams: (m.grams ?? 0) * share,
          chosenByHousehold: m.chosenByHousehold,
          status: NutritionLineStatus.counted,
          edibleShare: share,
          enterableUnits: m.enterableUnits,
          text: m.text,
        );
      }
    }
    return out;
  }
}
