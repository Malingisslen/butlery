import 'package:butlery/core/extensions/default_value_extensions.dart';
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

  /// A brine is vinegar and water (or just vinegar) poured over food: the
  /// liquid has to be at least this share of the food's weight, and vinegar
  /// at least [minVinegarShare] of the liquid, or it is a dressing or a sauce.
  static const double minBrineLiquidShare = 0.3;
  static const double minVinegarShare = 0.1;

  /// A quick pickle poured over vegetables can hold little liquid but a lot
  /// of sugar (a sweet-sour cucumber salad): from this share of the food's
  /// weight in sugar the section is a brine whatever its liquid.
  static const double minBrineSugarShare = 0.12;

  /// The pickled food is the recipe, not a side, from this share of what is
  /// eaten outside the brine: the figure is then hidden.
  static const double wholeRecipeShare = 0.5;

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
    final oilId = (table.curated('rapsolja') ?? table.curated('olja'))?.foodId;
    final oil = oilId == null ? null : table.food(oilId);
    if (oil == null) return lines;

    var eaten = 0.0;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].isCounted && !_served(sections[i])) {
        eaten += lines[i].grams ?? 0;
      }
    }
    // One bath per section; only what is in the bath's own section, plus a
    // batter or breading section of its own, goes into the fat.
    final bathOf = <String?, int>{};
    for (final i in bathIdx) {
      bathOf.putIfAbsent(sections[i], () => i);
    }
    final fried = {for (final k in bathOf.keys) k: 0.0};
    final breaded = {for (final k in bathOf.keys) k: false};
    final batter = <int>[];
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (!l.isCounted || _served(sections[i]) || _notFried(l)) continue;
      final g = l.grams ?? 0;
      final key = sections[i];
      if (_isBatterSection(key)) {
        batter.add(i);
      } else if (fried.containsKey(key)) {
        fried[key] = fried[key]! + g;
        if (_isBreading(l)) breaded[key] = true;
      }
    }
    if (fried.values.every((g) => g <= 0)) {
      // The fat has a section of its own: take the foods of every section
      // that is not a sauce or a side.
      final key = bathOf.keys.first;
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (!l.isCounted || _served(sections[i]) || _notFried(l)) continue;
        if (_isSauceSection(sections[i]) || _isBatterSection(sections[i])) {
          continue;
        }
        fried[key] = fried[key]! + (l.grams ?? 0);
        if (_isBreading(l)) breaded[key] = true;
      }
    }
    if (batter.isNotEmpty) {
      // The batter goes with the bath that holds the most food.
      final key = fried.entries
          .reduce((a, b) => a.value >= b.value ? a : b)
          .key;
      for (final i in batter) {
        fried[key] = fried[key]! + (lines[i].grams ?? 0);
      }
      breaded[key] = true;
    }
    final friedTotal = fried.values.fold(0.0, (a, b) => a + b);
    if (eaten <= 0 || friedTotal < minFriedShare * eaten) return lines;

    final out = [...lines];
    for (final i in bathIdx) {
      final grams = bathOf[sections[i]] == i ? fried[sections[i]]! : 0.0;
      if (grams > 0) {
        var absorbed =
            grams * (breaded[sections[i]]! ? breadedFatShare : plainFatShare);
        final cap = _bathGrams(lines[i].text);
        if (cap != null && cap < absorbed) absorbed = cap;
        out[i] = NutritionLine(
          name: lines[i].name,
          storageKey: lines[i].storageKey,
          food: oil,
          grams: absorbed,
          status: NutritionLineStatus.counted,
          relative: true,
          text: lines[i].text,
        );
      } else {
        out[i] = NutritionLine(
          name: lines[i].name,
          storageKey: lines[i].storageKey,
          status: NutritionLineStatus.skipped,
          text: lines[i].text,
        );
      }
    }
    return out;
  }

  static bool _notFried(NutritionLine l) =>
      _notFriedFood.hasMatch((l.food?.name.toLowerCase()).orEmpty()) ||
      _notFriedFood.hasMatch(l.name.toLowerCase());

  static bool _isBreading(NutritionLine l) =>
      _breading.hasMatch(l.name.toLowerCase()) ||
      _breading.hasMatch((l.food?.name.toLowerCase()).orEmpty());

  static bool _isBatterSection(String? s) =>
      s != null && _batterSection.hasMatch(s.toLowerCase());

  static bool _isSauceSection(String? s) =>
      s != null && _sauceSection.hasMatch(s.toLowerCase());

  static final _batterSection = RegExp(
    r'smet|paner|tempura|ströbröd|panko',
  );
  static final _sauceSection = RegExp(
    r'sås|dressing|dip|remoulad|kräm|puré|aioli|majonnäs|tillbehör',
  );

  // Foods cooked in water or served beside the fried food: never in the fat.
  static final _notFriedFood = RegExp(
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
  static final _sugarOrSalt = RegExp(r'^(?:socker|salt)(?![a-zåäö])');
  // Spices in the brine flavour it and are not the food that is pickled.
  static final _spice = RegExp(
    r'^(?:ingefära|peppar(?!rot)|svartpeppar|kryddpeppar|vitpeppar|lagerblad'
    r'|enbär|senapsfrö|kryddnejlika|nejlika|kanel(?!bull)|stjärnanis|anis'
    r'|korianderfrö|dillfrö|fänkålsfrö|kummin|kardemumma)',
  );

  /// A brine (vinegar, usually water, and the sugar or salt of the section)
  /// is poured over food and most of it stays in the jar: sugar spreads until
  /// the food and the brine are equally sweet, so the food ends up with its
  /// share of the brine by weight (checked against Livsmedelsverket's
  /// analysed pickled herring). It is read from the ratio of vinegar, water
  /// and sugar to the food, not from a weight of vinegar. A section whose
  /// liquid is small beside its food, or one served beside the dish, is a
  /// sauce and is left as written. When the pickled food is the recipe the
  /// estimate is too loose to show (Malin 20 Dec), so the recipe hides; as a
  /// side in a dish it keeps its estimate.
  static List<NutritionLine> _brine(
    List<NutritionLine> lines,
    List<String?> sections,
  ) {
    final out = [...lines];
    final handled = <String?>{};
    var eaten = 0.0;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].isCounted && !_served(sections[i])) {
        eaten += lines[i].grams ?? 0;
      }
    }
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (!l.isCounted || l.food == null) continue;
      if (!_vinegar.hasMatch(l.food!.name.toLowerCase())) continue;
      final section = sections[i];
      if (!handled.add(section)) continue;
      if (_served(section)) continue;
      final brine = <int>[];
      var vinegar = 0.0;
      var water = 0.0;
      var hasSugarOrSalt = false;
      var sugar = 0.0;
      var food = 0.0;
      var brineGrams = 0.0;
      for (var j = 0; j < lines.length; j++) {
        final m = lines[j];
        if (sections[j] != section || !m.isCounted || m.food == null) continue;
        final name = m.food!.name.toLowerCase();
        final g = m.grams ?? 0;
        if (_inBrine.hasMatch(name) || _spice.hasMatch(name)) {
          brine.add(j);
          brineGrams += g;
          if (_vinegar.hasMatch(name)) vinegar += g;
          if (name.startsWith('vatten')) water += g;
          if (_sugarOrSalt.hasMatch(name)) hasSugarOrSalt = true;
          if (name.startsWith('socker')) sugar += g;
        } else {
          food += g;
        }
      }
      final liquid = vinegar + water;
      if (vinegar <= 0 || food <= 0 || !hasSugarOrSalt) continue;
      if (liquid < minBrineLiquidShare * food &&
          sugar < minBrineSugarShare * food) {
        continue;
      }
      if (vinegar < minVinegarShare * liquid) continue;
      final others = eaten - brineGrams;
      if (others > 0 && food >= wholeRecipeShare * others) {
        for (final j in brine) {
          out[j] = lines[j].asWholeBrine();
        }
        continue;
      }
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
