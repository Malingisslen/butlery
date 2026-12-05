import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/page_reference_cleaner.dart';

/// What an imported recipe's references to other recipes turn into
/// (BUT-2518/2519 del 5).
///
/// [bakeIn] names parts the dish needs and the app does not have yet; each
/// becomes a missing part, so no allergen check reads the dish as safe.
/// [related] names side dishes and variants, which belong under Relaterade
/// recept and never block a check.
class PageReferenceClassification {
  final List<String> bakeIn;
  final List<String> related;

  const PageReferenceClassification({
    this.bakeIn = const [],
    this.related = const [],
  });

  static const empty = PageReferenceClassification();
}

/// Sorts the references in an imported recipe into parts the dish needs and
/// recipes it merely mentions. Pure and deterministic.
///
/// When in doubt a reference is a part: a needless "ej kontrollerat" costs the
/// user one tap, a missed part could read as "fri från". So only fixed
/// serving phrases and side-dish headings make a reference related, and only a
/// name that an ingredient row already covers makes a step's reference
/// nothing at all.
class PageReferenceClassifier {
  const PageReferenceClassifier._();

  static const maxNameLength = 60;

  /// The part a nameless reference ("Se sidan 90") under no heading becomes.
  static const unnamedPart = 'Del som saknas';

  /// The letters a name's word edges are measured against: Dart's `\b` is
  /// ASCII-only.
  static const letters = 'A-Za-zåäöÅÄÖéÉüÜ';
  static const _notLetterBefore = '(?<![$letters])';
  static const _notLetterAfter = '(?![$letters])';

  static final _sideDishHeading = RegExp(
    '^\\W*(?:tillbehör|till\\s+servering)$_notLetterAfter',
    caseSensitive: false,
  );

  static final _servingInRow = RegExp(
    '$_notLetterBefore(?:till\\s+servering|serveras?\\s+med)$_notLetterAfter',
    caseSensitive: false,
  );

  /// "Servera med", "serveras gärna med", "servera kakan ogarnerad eller
  /// med", "passar bra att äta till", "En trevlig variant", "se också". No
  /// bare "till": "gör krämen till fyllningen" is a part. A verb form before
  /// "med" ends the phrase: "servera kakan fylld med" serves nothing.
  static final _servingInStep = RegExp(
    '$_notLetterBefore(?:serveras?'
    '(?:\\s+(?!(?:${_clauseVerbs.join('|')})(?:d|t|da|de|a)?$_notLetterAfter)'
    '[$letters]+){0,2}?\\s+(?:eller\\s+)?(?:med|till)'
    '|passar\\s+(?:bra\\s+)?(?:att\\s+[$letters]+\\s+)?till'
    '|gott\\s+till'
    '|(?:en|som)\\s+(?:[$letters]+\\s+)?variant'
    '|se\\s+också)$_notLetterAfter',
    caseSensitive: false,
  );

  /// "1 sats vaniljkräm", "½ sats", "2 satser".
  static final _batchUnit = RegExp(
    '^\\s*[\\d½¼¾⅓⅔.,/\\s–-]*\\s*sats(?:er)?$_notLetterAfter',
    caseSensitive: false,
  );

  /// "Följ receptet till pot au feu", "gör krämen enligt receptet",
  /// "nougat enligt receptet på". Fixed phrases only: a reference without a
  /// page number is the shape most likely to be a false match.
  static final _followRecipe = RegExp(
    '${_notLetterBefore}följ\\s+receptet\\s+(?:för|till|på)\\s+([^.,;:!?()]+)',
    caseSensitive: false,
  );
  static final _byRecipe = RegExp(
    '${_notLetterBefore}gör\\s+([^.,;:!?()]+?)\\s+enligt\\s+receptet$_notLetterAfter'
    '|([$letters][^.,;:!?()]*?)\\s+enligt\\s+receptet\\s+på$_notLetterAfter',
    caseSensitive: false,
  );

  /// An amount and its unit at the start of a row: "1 sats", "100 – 200 g".
  static final leadingAmount = RegExp(
    '^[\\d½¼¾⅓⅔.,/\\s–-]*\\s*'
    '(?:(?:sats(?:er)?|dl|cl|ml|l|g|kg|msk|tsk|krm|st|portion(?:er)?|burk|paket|förp\\.?)$_notLetterAfter\\s*)?',
    caseSensitive: false,
  );
  static final _orTail = RegExp(
    '\\s+eller$_notLetterAfter.*\$',
    caseSensitive: false,
  );
  static final _butTail = RegExp(
    '[\\s,]+(?:men|och\\s+uteslut|utan)$_notLetterAfter.*\$',
    caseSensitive: false,
  );
  static final _notAName = RegExp(
    '^(?:bild|foto|recept(?:et)?|se|sidan)\$',
    caseSensitive: false,
  );

  static final _trailingPreposition = RegExp(
    '\\s+(?:enligt(?:\\s+recept(?:et)?)?|på|i|till|för|med|av)\$',
    caseSensitive: false,
  );
  static final _pointerLeadIn = RegExp(
    '^(?:se\\s+(?:också\\s+)?)?(?:recept(?:et)?\\s+)?(?:på|till|för)\\s+',
    caseSensitive: false,
  );
  static final _leadingArticle = RegExp(
    '^(?:den|det|de)\\s+',
    caseSensitive: false,
  );

  static final _word = RegExp('[$letters]+');
  static const _definite = ['arna', 'erna', 'orna', 'na', 'en', 'et', 'n'];
  static const _stopWords = {
    'och',
    'med',
    'till',
    'för',
    'på',
    'av',
    'i',
    'den',
    'det',
    'de',
    'som',
    'gör',
    'ordning',
    'recept',
    'receptet',
    'sidan',
    'se',
    'också',
    'eller',
    'men',
    'utan',
    'samt',
    'gärna',
    'en',
    'ett',
    'dem',
    'sedan',
    'lite',
    'mer',
    'att',
    'är',
    'så',
    'om',
    'när',
    'ex',
    'annan',
    'annat',
    'andra',
  };
  static const _imperatives = {
    'gör',
    'rosta',
    'smaksätt',
    'täck',
    'bred',
    'fyll',
    'tillsätt',
    'blanda',
    'lägg',
    'koka',
    'vispa',
    'servera',
    'garnera',
    'pensla',
    'häll',
    'strö',
  };
  static final _lastPreposition = RegExp(
    '^.*$_notLetterBefore(?:med|i|ordning|av)\\s+',
    caseSensitive: false,
  );

  static const _joiners = {'och', 'eller', 'samt', 'plus'};

  /// A step can hold two foods, either of which could be the part.
  static final _joinMark = RegExp('[,&/+]');

  static final _sentenceBreak = RegExp(r'(?<=[.!?])\s+(?=[A-ZÅÄÖ])');

  /// Verbs that start a new instruction after "och" or a comma: "servera med
  /// grädde och bred nougaten" is two clauses. "eller" starts no new clause,
  /// so "servera med grädde eller täck med glasyr" keeps its serving phrase.
  static final _clauseVerbs = {
    ..._imperatives,
    ...('toppa dekorera ringla klicka spritsa montera stek grädda låt ställ '
            'skär hacka riv värm doppa rulla sätt ta täck bre fylla fylld '
            'fyllda')
        .split(' '),
  };
  static final _clauseBreak = RegExp(
    '(?:[;:]|,\\s*(?=(?:${_clauseVerbs.join('|')})$_notLetterAfter)'
    '|$_notLetterBefore(?:och|samt|sedan|därefter)\\s+'
    '(?=(?:${_clauseVerbs.join('|')})$_notLetterAfter))',
    caseSensitive: false,
  );

  /// The reference itself, right after its name: "(se s. 38)", ", sidan 90",
  /// " på sidan 77".
  static final _leadingReference = RegExp(
    '^\\s*(?:\\([^()]*\\)'
    '|,?\\s*(?:se\\s+)?(?:(?:recept(?:et)?|beredning)\\s+)?(?:på\\s+)?'
    '(?:sidan|sid\\.?|s\\.)\\s*\\d{1,3}(?:\\s*[-–]\\s*\\d{1,3})?)',
    caseSensitive: false,
  );
  static final _relativeClause = RegExp(
    '^[\\s,]*som$_notLetterAfter',
    caseSensitive: false,
  );
  static final _clauseEnd = RegExp('[.;:!?()]');

  static PageReferenceClassification classify(
    Recipe original,
    PageReferenceCleanResult cleaned,
  ) {
    final core = original.core;
    final structured = core.structuredIngredients;
    final aligned =
        structured != null && structured.length == core.ingredients.length;

    final bakeIn = <String>[];
    final related = <String>[];
    // A reference that names nothing is a part all the same, under its row's
    // heading or [unnamedPart]; it is never dropped and never related.
    void add(List<String> into, String raw, {String? heading}) {
      final name = normalizeName(raw);
      if (name.isNotEmpty) return into.add(name);
      final fallback = normalizeName(heading.orEmpty());
      bakeIn.add(fallback.isEmpty ? unnamedPart : fallback);
    }

    final referencedRows = <int>{};
    for (final ref in cleaned.references) {
      if (ref.kind != PageReferenceKind.ingredient) continue;
      referencedRows.add(ref.sourceIndex);
      final row = aligned ? structured[ref.sourceIndex] : null;
      final text = ref.sourceIndex < core.ingredients.length
          ? core.ingredients[ref.sourceIndex]
          : ref.context;
      final name = row != null ? _cleanRowName(row, ref.context) : ref.context;
      add(
        _isSideDishRow(row, text) ? related : bakeIn,
        name,
        heading: row?.section,
      );
    }

    for (var i = 0; i < core.ingredients.length; i++) {
      if (referencedRows.contains(i)) continue;
      final row = aligned ? structured[i] : null;
      final text = core.ingredients[i];
      final isBatch = row != null
          ? _isBatchUnit(row.unit) || _batchUnit.hasMatch(row.raw)
          : _batchUnit.hasMatch(text);
      if (!isBatch) continue;
      final name = row?.name ?? text;
      _isSideDishRow(row, text) ? add(related, name) : add(bakeIn, name);
    }

    final ingredientWords = _ingredientWords(cleaned.recipe);
    final steps = core.instructions;
    for (final ref in cleaned.references) {
      if (ref.kind != PageReferenceKind.step) continue;
      final step = ref.sourceIndex < steps.length ? steps[ref.sourceIndex] : '';
      if (_servingInStep.hasMatch(_clauseWith(step, ref.context))) {
        add(related, _stepName(ref.context));
      } else if (!_coveredByIngredient(ref.context, ingredientWords)) {
        add(bakeIn, _stepName(ref.context));
      }
    }

    for (final step in cleaned.recipe.core.instructions) {
      for (final m in _followRecipe.allMatches(step)) {
        add(bakeIn, m[1]!);
      }
      for (final m in _byRecipe.allMatches(step)) {
        add(bakeIn, m[1] != null ? _stepName(m[1]!) : _lastWords(m[2]!, 3));
      }
    }

    final bakeInKeys = {for (final n in bakeIn) n.toLowerCase()};
    return PageReferenceClassification(
      bakeIn: _unique(bakeIn),
      related: _unique([
        for (final n in related)
          if (!bakeInKeys.contains(n.toLowerCase())) n,
      ]),
    );
  }

  /// The name a part is shown under: no amount, no "eller …", no trailing
  /// punctuation, first letter upper case, at most [maxNameLength] characters.
  static String normalizeName(String raw) {
    final dash = raw.lastIndexOf(RegExp(r'\s[–-]\s'));
    var name = (dash >= 0 ? raw.substring(dash + 3) : raw)
        .split(',')
        .first
        .replaceFirst(leadingAmount, '')
        .replaceFirst(_orTail, '')
        .replaceFirst(_butTail, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s,;:.!?–()"-]+|[\s,;:.!?–()"-]+$'), '')
        .replaceFirst(_trailingPreposition, '')
        .replaceFirst(_pointerLeadIn, '')
        .replaceFirst(_leadingArticle, '')
        .trim();
    if (name.isEmpty || _notAName.hasMatch(name)) return '';
    if (name.length > maxNameLength) {
      name = name.substring(0, maxNameLength).trimRight();
    }
    return name[0].toUpperCase() + name.substring(1);
  }

  static bool _isBatchUnit(String? unit) {
    final u = unit?.trim().toLowerCase();
    return u == 'sats' || u == 'satser';
  }

  static bool _isSideDishRow(RecipeIngredient? row, String text) {
    final section = row?.section;
    if (section != null && _sideDishHeading.hasMatch(section)) return true;
    return _servingInRow.hasMatch(text);
  }

  /// The structured name without what the cleaner already took out of the
  /// row text; falls back to the cleaned text.
  static String _cleanRowName(RecipeIngredient row, String context) {
    final name = row.name.trim();
    final lower = context.toLowerCase();
    return name.isNotEmpty && lower.contains(name.toLowerCase())
        ? name
        : context;
  }

  /// The clause a step's reference stands in: from the last clause break
  /// before the end of [context] to that end, plus a "som …" clause right
  /// after the reference ("cous-cous-gryn (se s. 38) som passar bra till
  /// grytor"). A serving phrase in another clause says nothing about this
  /// reference. When [context] is not in the step word for word, only
  /// [context] is searched.
  static String _clauseWith(String step, String context) {
    final lower = context.toLowerCase();
    if (lower.isEmpty) return context;
    for (final sentence in step.split(_sentenceBreak)) {
      final at = sentence.toLowerCase().indexOf(lower);
      if (at < 0) continue;
      final end = at + context.length;
      var start = _clauseStart(sentence, end);
      final open = sentence.lastIndexOf('(', at);
      if (open >= start && !sentence.substring(open, at).contains(')')) {
        start = open + 1;
      }
      final before = sentence.substring(start, end);
      final rest = sentence.substring(end).replaceFirst(_leadingReference, '');
      if (!_relativeClause.hasMatch(rest)) return before;
      final stop = rest.indexOf(_clauseEnd);
      final relative = rest.substring(0, stop < 0 ? rest.length : stop);
      final cut = _clauseBreak.firstMatch(relative)?.start;
      return '$before ${relative.substring(0, cut ?? relative.length)}';
    }
    return context.substring(_clauseStart(context, context.length));
  }

  static int _clauseStart(String text, int end) {
    var start = 0;
    for (final m in _clauseBreak.allMatches(text.substring(0, end))) {
      start = m.end;
    }
    return start;
  }

  static Set<String> _ingredientWords(Recipe cleaned) {
    final core = cleaned.core;
    final texts = [
      ...?core.structuredIngredients?.map((r) => r.name),
      ...core.ingredients,
    ];
    return {
      for (final t in texts)
        for (final m in _word.allMatches(t.toLowerCase())) m[0]!,
    };
  }

  /// A step that only does something to a food already among the
  /// ingredients ("Rosta nötterna") names no part. Only the last word is
  /// compared, whole or by its whole stem, never as part of a longer word:
  /// "ost" is not "rostad", "nötter" is not "hasselnötter". A context that
  /// could name two foods ("smör och vaniljkräm", "krämen med smör") is a
  /// part, since either could be the one on the page.
  static bool _coveredByIngredient(String context, Set<String> words) {
    final lower = context.toLowerCase();
    if (_joinMark.hasMatch(lower)) return false;
    final lead = _lastPreposition.firstMatch(lower);
    final leadWords = _wordsOf((lead?[0]).orEmpty());
    final rest = _wordsOf(lower.substring(lead?.end ?? 0));
    if (rest.isEmpty || rest.any(_joiners.contains)) return false;
    if (leadWords.any(
      (w) => !_stopWords.contains(w) && !_imperatives.contains(w),
    )) {
      return false;
    }
    final head = rest.last;
    if (_stopWords.contains(head)) return false;
    final stem = _stem(head);
    return words.any((w) => w == head || _stem(w) == stem);
  }

  static List<String> _wordsOf(String text) => [
    for (final m in _word.allMatches(text)) m[0]!,
  ];

  /// "nötterna" -> "nöt", "krämen" -> "kräm", "fisken" -> "fisk".
  static String _stem(String word) {
    var stem = word;
    for (final ending in _definite) {
      if (stem.length - ending.length >= 3 && stem.endsWith(ending)) {
        stem = stem.substring(0, stem.length - ending.length);
        break;
      }
    }
    for (final plural in const ['er', 'ar', 'or']) {
      if (stem.length - plural.length >= 3 && stem.endsWith(plural)) {
        stem = stem.substring(0, stem.length - plural.length);
        break;
      }
    }
    final n = stem.length;
    if (n >= 4 &&
        stem[n - 1] == stem[n - 2] &&
        !'aeiouyåäö'.contains(stem[n - 1])) {
      stem = stem.substring(0, n - 1);
    }
    return stem;
  }

  /// A step's reference names what the step does as well as the part:
  /// "Gör i ordning nougaten" and "Smaksätt med nougaten" name "Nougat", and
  /// "Gör fyllningen enligt" names "Fyllning".
  static String _stepName(String context) {
    var name = context
        .replaceFirst(_lastPreposition, '')
        .trim()
        .replaceFirst(_trailingPreposition, '');
    final words = name.split(RegExp(r'\s+'));
    if (words.length > 1 && _imperatives.contains(words.first.toLowerCase())) {
      name = words.skip(1).join(' ');
    }
    return _withoutDefiniteEnding(name);
  }

  /// One word in definite form reads as a name without it: "nougaten" ->
  /// "nougat", "röran" -> "röra", "nötterna" -> "nötter". Longer names are
  /// left alone ("Pot au feu").
  static String _withoutDefiniteEnding(String name) {
    if (name.contains(' ') || name.length < 5) return name;
    final lower = name.toLowerCase();
    for (final (ending, cut) in const [
      ('arna', 2),
      ('erna', 2),
      ('orna', 2),
      ('en', 2),
      ('et', 2),
      ('an', 1),
    ]) {
      if (lower.endsWith(ending)) return name.substring(0, name.length - cut);
    }
    return name;
  }

  /// "Bred ut nougat enligt receptet på" names the nougat, not the verb.
  static String _lastWords(String text, int count) {
    final words = text.trim().split(RegExp(r'\s+'));
    return words
        .sublist(words.length > count ? words.length - count : 0)
        .join(' ');
  }

  static List<String> _unique(List<String> names) {
    final seen = <String>{};
    return [
      for (final n in names)
        if (seen.add(n.toLowerCase())) n,
    ];
  }
}
