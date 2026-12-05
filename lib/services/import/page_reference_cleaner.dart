import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';

/// Where a removed page reference stood.
enum PageReferenceKind { ingredient, step }

/// A cookbook page reference the cleaner took out of an imported recipe
/// ("1 sats vaniljkräm, sidan 90", "Pochera äggen (recept på sidan 87)").
///
/// [index] is the row's position in the recipe AFTER cleaning, or null when
/// the whole row was the reference and was dropped. [sourceIndex] is its
/// position BEFORE cleaning, so the row's unit and heading can still be read
/// when the row itself is gone. [context] is the text that names what the
/// page holds, for matching against the user's recipes.
class PageReference {
  final PageReferenceKind kind;
  final int? index;
  final int sourceIndex;
  final String context;

  const PageReference({
    required this.kind,
    required this.index,
    required this.sourceIndex,
    required this.context,
  });

  @override
  String toString() => 'PageReference($kind, $index, "$context")';
}

class PageReferenceCleanResult {
  final Recipe recipe;
  final List<PageReference> references;

  const PageReferenceCleanResult(this.recipe, this.references);
}

/// Takes cookbook page references out of an imported recipe's ingredient
/// rows and steps. A page number means nothing inside the app, and left in
/// place it reads as part of the ingredient's name.
///
/// Deterministic and conservative: a page word counts only when a page
/// number follows it, and never when the number is a time or a measure
/// ("stek på ena sidan 3 minuter").
class PageReferenceCleaner {
  const PageReferenceCleaner._();

  /// Dart's `\b` is ASCII-only, so word edges are spelled out with å, ä, ö.
  static const _notLetterBefore = r'(?<![A-Za-zåäöÅÄÖ])';
  static const _notLetterAfter = r'(?![A-Za-zåäöÅÄÖ])';

  static const _pageNumber =
      r'\d{1,3}(?:\s*[-–]\s*\d{1,3})?'
      r'(?!\s*(?:min|sek|tim|h(?![A-Za-zåäöÅÄÖ])|°|grader|cm|mm|dl|cl|ml|l(?![A-Za-zåäöÅÄÖ])|g(?![A-Za-zåäöÅÄÖ])|kg|st(?![A-Za-zåäöÅÄÖ])|%|msk|tsk|krm|port|gång|ggr))'
      r'(?!\d|,\d)';

  /// "sidan 90", "sid 86", "sid. 86", and "s. 10" only after "se".
  static const _page =
      _notLetterBefore +
      r'(?:(?:sidan|sid\.?)\s*|(?<=(?<![A-Za-zåäöÅÄÖ])se\s)s\.\s*)' +
      _pageNumber;

  static final _pageRe = RegExp(_page, caseSensitive: false);

  /// "(se s. 10)", "(recept på sidan 87)", "(se också receptet på X på sidan 37)".
  static final _parenthetical = RegExp(
    r'\s*\(([^()]{0,80}?)' + _page + r'([^()]{0,40})\)',
    caseSensitive: false,
  );

  /// ", sidan 90", ", se sidan 86", ", se recept på sid 62-63", ", beredning sidan 87".
  static final _commaTail = RegExp(
    r'\s*,\s*(?:se\s+)?(?:(?:recept(?:et)?|beredning)\s+)?(?:på\s+)?' + _page,
    caseSensitive: false,
  );

  /// "ratatouille på sidan 10", "vaniljkräm se sidan 90", "recept sidan 53".
  static final _inlineTail = RegExp(
    r'\s+(?:som\s+finns\s+)?(?:se\s+)?(?:(?:recept(?:et)?)\s+)?(?:på\s+)?' +
        _page,
    caseSensitive: false,
  );

  /// A sentence that is only a pointer elsewhere in the book.
  static final _referenceSentence = RegExp(
    '^\\W*(?:recept(?:et)?|se|bild|foto)$_notLetterAfter'
    '|${_notLetterBefore}finns\\s+(?:på|i)\\s+$_page',
    caseSensitive: false,
  );

  /// The book's own commentary ("Läs mer på sid 120"): removed, but it names
  /// no recipe, so it is not handed on as a reference.
  static final _commentarySentence = RegExp(
    r'^\W*läs\s+mer' + _notLetterAfter,
    caseSensitive: false,
  );

  static final _pictureOnly = RegExp(
    r'^\W*(?:bild|foto)\W*$',
    caseSensitive: false,
  );

  /// A sentence ends at . ! or ?, but not at the abbreviation in "sid. 86"
  /// or "se s. 10", which would cut the reference in two.
  static final _sentenceEnd = RegExp(
    r'(?<=[.!?])(?<![Ss]id\.)(?<!(?<![A-Za-zåäöÅÄÖ])[Ss]\.)\s+',
  );
  static final _leadIn = RegExp(
    r'^\s*(?:se\s+(?:också\s+)?)?(?:recept(?:et)?\s+)?(?:på|till|för)?\s*',
    caseSensitive: false,
  );

  static PageReferenceCleanResult clean(Recipe recipe) {
    final core = recipe.core;
    final references = <PageReference>[];

    final ingredients = <String>[];
    final keptIngredientIndexes = <int>[];
    for (var i = 0; i < core.ingredients.length; i++) {
      final line = core.ingredients[i];
      final cleaned = _cleanText(line, sentences: true);
      final namesNothing = cleaned.text.isEmpty && cleaned.contexts.isEmpty;
      if (cleaned.changed && !namesNothing) {
        references.add(
          PageReference(
            kind: PageReferenceKind.ingredient,
            index: cleaned.text.isEmpty ? null : ingredients.length,
            sourceIndex: i,
            context: cleaned.text.isEmpty
                ? cleaned.contexts.join(' ')
                : cleaned.text,
          ),
        );
      }
      if (cleaned.text.isEmpty) continue;
      ingredients.add(cleaned.text);
      keptIngredientIndexes.add(i);
    }

    final structured = core.structuredIngredients;
    List<RecipeIngredient>? cleanedStructured;
    if (structured != null && structured.length == core.ingredients.length) {
      cleanedStructured = [
        for (final i in keptIngredientIndexes) _cleanIngredient(structured[i]),
      ];
    } else {
      cleanedStructured = structured;
    }

    final instructions = <String>[];
    final keptStepIndexes = <int>[];
    for (var i = 0; i < core.instructions.length; i++) {
      final cleaned = _cleanText(core.instructions[i], sentences: true);
      for (final context in cleaned.contexts) {
        references.add(
          PageReference(
            kind: PageReferenceKind.step,
            index: cleaned.text.isEmpty ? null : instructions.length,
            sourceIndex: i,
            context: context,
          ),
        );
      }
      if (cleaned.text.isEmpty) continue;
      instructions.add(cleaned.text);
      keptStepIndexes.add(i);
    }

    final noChange =
        ingredients.length == core.ingredients.length &&
        instructions.length == core.instructions.length &&
        _same(ingredients, core.ingredients) &&
        _same(instructions, core.instructions) &&
        _sameRows(cleanedStructured, structured);
    if (noChange && references.isEmpty) {
      return PageReferenceCleanResult(recipe, const []);
    }

    final sections = core.instructionSections;
    final cleanedSections =
        sections != null && sections.length == core.instructions.length
        ? _keptSections(sections, keptStepIndexes)
        : sections;

    return PageReferenceCleanResult(
      Recipe(
        core: core.copyWith(
          ingredients: ingredients,
          structuredIngredients: cleanedStructured,
          instructions: instructions,
          instructionSections: cleanedSections,
        ),
        type: recipe.type,
        socialData: recipe.socialData,
        realtimeData: recipe.realtimeData,
        offlineData: recipe.offlineData,
        rev: recipe.rev,
      ),
      references,
    );
  }

  static bool _same(List<String> a, List<String> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameRows(List<RecipeIngredient>? a, List<RecipeIngredient>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  /// A dropped step's heading moves to the next kept step that has none, so
  /// the rest of that section keeps its heading.
  static List<String> _keptSections(List<String> sections, List<int> kept) {
    final result = <String>[];
    var carried = '';
    var next = 0;
    for (var i = 0; i < sections.length; i++) {
      final isKept = next < kept.length && kept[next] == i;
      if (!isKept) {
        if (sections[i].trim().isNotEmpty) carried = sections[i];
        continue;
      }
      next++;
      result.add(sections[i].trim().isEmpty ? carried : sections[i]);
      carried = '';
    }
    return result;
  }

  static RecipeIngredient _cleanIngredient(RecipeIngredient ingredient) {
    final name = _cleanText(ingredient.name).text;
    final note = ingredient.note == null
        ? null
        : _cleanText(ingredient.note!).text;
    final raw = _cleanText(ingredient.raw, sentences: true).text;
    if (name == ingredient.name &&
        note == ingredient.note &&
        raw == ingredient.raw) {
      return ingredient;
    }
    return RecipeIngredient(
      amount: ingredient.amount,
      unit: ingredient.unit,
      name: name.isEmpty ? ingredient.name : name,
      note: (note?.isEmpty ?? true) ? null : note,
      raw: raw.isEmpty ? ingredient.raw : raw,
      section: ingredient.section,
      ingredientId: ingredient.ingredientId,
    );
  }

  static _Cleaned _cleanText(String text, {bool sentences = false}) {
    if (!_pageRe.hasMatch(text)) return _Cleaned(text, const [], false);
    final contexts = <String>[];

    var working = text;
    if (sentences) {
      final kept = StringBuffer();
      var start = 0;
      var separator = '';
      for (final end in [..._sentenceEnd.allMatches(working), null]) {
        final sentence = working.substring(start, end?.start ?? working.length);
        final nextSeparator = (end?[0]).orEmpty();
        start = end?.end ?? working.length;
        // A dropped sentence leaves the break that came before it, so a
        // line break between two kept sentences survives.
        if (_isKeptSentence(sentence, contexts)) {
          if (kept.isNotEmpty) kept.write(separator);
          kept.write(sentence);
          separator = nextSeparator;
        } else if (kept.isEmpty) {
          separator = nextSeparator;
        }
      }
      working = kept.toString();
    }

    working = working.replaceAllMapped(_parenthetical, (m) {
      final inner = _tidy('${m[1]} ${m[2]}'.replaceFirst(_leadIn, ''));
      contexts.add(
        inner.isNotEmpty ? inner : _wordsBefore(working, m.start),
      );
      return '';
    });
    working = working.replaceAllMapped(_commaTail, (m) {
      contexts.add(_wordsBefore(working, m.start));
      return '';
    });
    working = working.replaceAllMapped(_inlineTail, (m) {
      contexts.add(_wordsBefore(working, m.start));
      return '';
    });

    // An empty context is handed on too: a reference that names nothing
    // ("(se sidan 90)") still points at something the dish needs.
    return _Cleaned(_tidy(working), contexts, true);
  }

  static bool _isKeptSentence(String sentence, List<String> contexts) {
    if (!_pageRe.hasMatch(sentence)) return true;
    if (_commentarySentence.hasMatch(sentence)) return false;
    if (!_referenceSentence.hasMatch(sentence)) return true;
    final named = _tidy(
      sentence
          .replaceAll(_parenthetical, '')
          .replaceAll(_commaTail, '')
          .replaceAll(_inlineTail, ''),
    );
    // "Bild på sidan 3" points at a picture, not at a recipe.
    if (!_pictureOnly.hasMatch(named)) contexts.add(named);
    return false;
  }

  /// Up to four words before [end], the name a reference usually follows.
  static String _wordsBefore(String text, int end) {
    final before = text.substring(0, end).split(RegExp(r'[.;:!?]')).last;
    final words = before
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final start = words.length > 4 ? words.length - 4 : 0;
    return _tidy(words.sublist(start).join(' '));
  }

  static String _tidy(String text) => text
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .replaceAll(RegExp(r'\s+([,.;:!?])'), r'$1')
      .replaceAll(RegExp(r',(?=[.;:!?])'), '')
      .replaceAll(RegExp(r'^[\s,;:–-]+|[\s,;:–-]+$'), '')
      .trim();
}

class _Cleaned {
  final String text;
  final List<String> contexts;
  final bool changed;

  const _Cleaned(this.text, this.contexts, this.changed);
}
