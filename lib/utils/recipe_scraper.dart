/// Advanced recipe extraction system providing comprehensive HTML parsing and structured data extraction for recipe import.
/// This utility provides sophisticated recipe parsing from web content, supporting both JSON-LD structured data
/// and Microdata formats commonly used on recipe websites. It consolidates recipe extraction logic while providing
/// robust parsing capabilities for international recipe import with comprehensive error handling and data validation
/// for reliable recipe content extraction and import functionality.
/// **Extraction Capabilities:**
/// - **JSON-LD Support**: Advanced parsing of Recipe schema.org structured data
/// - **Microdata Parsing**: Fallback support for Microdata recipe markup
/// - **Multi-format Support**: Handles various recipe website formats and structures
/// **Supported Data Formats:**
/// ```
/// // JSON-LD Recipe format
/// <script type="application/ld+json">
/// {"@type": "Recipe", "name": "...", "recipeIngredient": [...], ...}
/// </script>
/// // Microdata Recipe format
/// <div itemscope itemtype="http://schema.org/Recipe">
///   <span itemprop="name">Recipe Name</span>
///   <span itemprop="recipeIngredient">Ingredient 1</span>
///   ...
/// </div>
/// ```
/// **Usage Examples:**
/// ```dart
/// final recipeData = extractRecipeFromHtml(htmlContent);
/// if (recipeData != null) {
///   final name = recipeData['name'];
///   final ingredients = recipeData['recipeIngredient'];
///   final instructions = recipeData['recipeInstructions'];
/// }
/// ```

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart';
import 'package:html_unescape/html_unescape.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/parsing/page_lines.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/utils/recipe_data_repair.dart';
import 'package:butlery/utils/recipe_html_rows.dart';
import 'package:butlery/utils/recipe_html_steps.dart';

/// Result of recipe extraction, distinguishing "no structured data found"
/// from "structured data found but no recipe in it".
class RecipeExtractionResult {
  final Map<String, dynamic>? data;

  /// Whether any JSON-LD or Microdata blocks were found at all.
  final bool hadStructuredData;

  const RecipeExtractionResult({this.data, this.hadStructuredData = false});
}

Map<String, dynamic>? extractRecipeFromHtml(String html) {
  return extractRecipeFromHtmlDetailed(html).data;
}

/// Detailed extraction that reports whether structured data blocks existed.
RecipeExtractionResult extractRecipeFromHtmlDetailed(String html) =>
    extractRecipeFromDocument(html_parser.parse(html));

/// [extractRecipeFromHtmlDetailed] on a page the caller already parsed, so a
/// caller that reads the same page again does not parse it twice.
RecipeExtractionResult extractRecipeFromDocument(Document document) {
  // Primary extraction: Attempt JSON-LD structured data first
  final jsonLdResult = _extractJsonLd(document);
  if (jsonLdResult.data != null) {
    return RecipeExtractionResult(
      data: _withStepsFromHtml(
        _withRowsFromHtml(
          repairRecipeData(jsonLdResult.data!, document),
          document,
        ),
        document,
      ),
      hadStructuredData: true,
    );
  }

  // Fallback extraction: Parse Microdata format for broader compatibility
  final recipeElements = document.querySelectorAll(
    '[itemscope][itemtype="http://schema.org/Recipe"], '
    '[itemscope][itemtype="https://schema.org/Recipe"]',
  );
  if (recipeElements.isNotEmpty) {
    final recipeElem = recipeElements.first;
    return RecipeExtractionResult(
      data: _withStepsFromHtml(_parseRecipeMicrodata(recipeElem), document),
      hadStructuredData: true,
    );
  }

  // No recipe data found — report whether any JSON-LD existed at all
  return RecipeExtractionResult(
    hadStructuredData: jsonLdResult.hadJsonLdBlocks,
  );
}

/// [data] with the rows the page shows when it holds none of its own.
Map<String, dynamic> _withRowsFromHtml(
  Map<String, dynamic> data,
  Document document,
) {
  final own = data['recipeIngredient'];
  if (own != null && own != '' && !(own is List && own.isEmpty)) return data;
  final rows = ingredientRowsFromHtml(document);
  return rows.isEmpty ? data : {...data, 'recipeIngredient': rows};
}

/// [data] with steps from the page's HTML when its own steps read as none,
/// so every reader of the structured data gets them without a further fetch
/// or tier.
Map<String, dynamic> _withStepsFromHtml(
  Map<String, dynamic> data,
  Document document,
) {
  final own = data['recipeInstructions'];
  if (own is String && own.trim().isNotEmpty) return data;
  if (recipeInstructionTexts(own).isNotEmpty) return data;
  final steps = recipeStepsFromHtml(document);
  if (steps.isEmpty) return data;
  return {...data, 'recipeInstructions': steps};
}

/// Internal result from JSON-LD extraction.
class _JsonLdResult {
  final Map<String, dynamic>? data;
  final bool hadJsonLdBlocks;
  const _JsonLdResult({this.data, this.hadJsonLdBlocks = false});
}

/// Checks whether a JSON-LD @type value represents a Recipe.
/// Handles plain string ("Recipe"), URL-format ("https://schema.org/Recipe"),
/// and array-wrapped variants (["Recipe"]).
bool _isRecipeType(dynamic type) => _isSchemaType(type, 'Recipe');

bool _isSchemaType(dynamic type, String name) {
  if (type is String) {
    return type == name || type.endsWith('/$name');
  }
  if (type is List) {
    return type.any((item) => item is String && _isSchemaType(item, name));
  }
  return false;
}

/// Whether a `type` attribute value denotes JSON-LD.
///
/// Compares the media type's ESSENCE, so `application/ld+json; charset=utf-8`
/// counts. Callers pass the value as the HTML parser resolved it, which is
/// what makes an entity-encoded `+` (Arla.se writes `application/ld&#x2B;json`)
/// arrive here already decoded.
bool isJsonLdMediaType(String? typeAttribute) {
  if (typeAttribute == null) return false;
  return typeAttribute.split(';').first.trim().toLowerCase() ==
      'application/ld+json';
}

/// Decodes the text of a JSON-LD block.
///
/// Strict first. Some sites leave a raw line break inside a string, which JSON
/// forbids and which would cost the whole recipe, so a block that fails is
/// read once more with the control characters inside its strings escaped
/// (BUT-2697), and then with the quotes inside its HTML tags escaped too
/// (`"<a href="/x">"`). Throws [FormatException] when that fails as well.
dynamic decodeJsonLd(String source) {
  try {
    return json.decode(source);
  } on FormatException {
    try {
      return json.decode(_withControlsEscaped(source));
    } on FormatException {
      final quoted = source.replaceAllMapped(
        _htmlTag,
        (tag) => tag[0]!.replaceAll(_bareQuote, r'\"'),
      );
      return json.decode(_withControlsEscaped(quoted));
    }
  }
}

String _withControlsEscaped(String source) => source.replaceAllMapped(
  _jsonString,
  (string) => string[0]!.replaceAllMapped(
    _controlCharacter,
    (c) => '\\u${c[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
  ),
);

final _htmlTag = RegExp(r'<[a-zA-Z][^<>]*>');
final _bareQuote = RegExp(r'(?<!\\)"');

final _jsonString = RegExp(r'"[^"\\]*(?:\\.[^"\\]*)*"', dotAll: true);
final _controlCharacter = RegExp(r'[\u0000-\u001F]');

/// Finds a `<script …>` opening tag in raw source. Deliberately dumber than a
/// media-type matcher: it locates the tag, and [isJsonLdScriptOpeningTag]
/// decides what the tag IS.
///
/// The trailing `>` is optional so a truncated final tag is still found. Such
/// a tag can carry no usable `type`, and the predicate refuses it — which is
/// what `HtmlSanitizer.sanitize` does with it too, so both halves agree on
/// the malformed case instead of one warning and the other going quiet.
final RegExp scriptOpeningTagPattern = RegExp(
  r'<script\b[^>]*>?',
  caseSensitive: false,
);

/// Whether a `<script …>` OPENING TAG denotes JSON-LD.
///
/// Decides on the PARSED tag rather than on its source text, so `type` is read
/// as an attribute and its value arrives with character references resolved —
/// the two properties a regex over raw source cannot have at once. A `type=`
/// sitting inside some other attribute's value is not an attribute and does
/// not count; `application/ld&plus;json` and the semicolon-less numeric
/// spellings do, because the parser resolves each to `+`.
///
/// Pass the tag as the SOURCE spells it. Named character references are
/// case-sensitive (`&plus;` resolves, `&PLUS;` does not), so a case-folded
/// copy is a different question with a different answer.
///
/// Takes an opening tag, not a document — no source-offset mapping, and no
/// second parse of the page.
bool isJsonLdScriptOpeningTag(String openingTag) {
  // An attribute NAME is never entity-decoded, so a tag whose source has no
  // `type` substring cannot yield a `type` attribute. Skips the parse for any
  // tag carrying no `type` at all.
  if (!openingTag.toLowerCase().contains('type')) return false;
  final element = html_parser.parseFragment(openingTag).querySelector('script');
  return isJsonLdMediaType(element?.attributes['type']);
}

/// Private helper: extracts JSON-LD of type "Recipe" if present.
_JsonLdResult _extractJsonLd(Document document) {
  // Read the attribute off the PARSED document rather than matching raw
  // source. Arla.se writes `type="application/ld&#x2B;json"` — the plus sign
  // as a character reference — which a regex over the source never matches
  // while a compliant parser resolves it (BUT-2020).
  final scripts = document
      .querySelectorAll('script')
      .where((e) => isJsonLdMediaType(e.attributes['type']))
      .toList();

  final hadBlocks = scripts.isNotEmpty;

  for (final script in scripts) {
    final content = script.text.trim();
    if (content.isEmpty) continue;
    try {
      final decoded = decodeJsonLd(content);
      final recipe = _recipeIn(decoded);
      if (recipe != null) {
        return _JsonLdResult(
          data: Map<String, dynamic>.from(recipe),
          hadJsonLdBlocks: true,
        );
      }
    } catch (e) {
      debugPrint('JSON-LD parse error: $e');
      continue;
    }
  }
  return _JsonLdResult(hadJsonLdBlocks: hadBlocks);
}

/// What a page's own object can hold its recipe under: a graph (WordPress with
/// Yoast), or the article the recipe belongs to.
const _recipeHolders = ['@graph', 'recipe', 'mainEntity', 'mainEntityOfPage'];

Map<String, dynamic>? _recipeIn(dynamic value, {int depth = 0}) {
  if (depth > 4) return null;
  if (value is List) {
    for (final item in value) {
      final recipe = _recipeIn(item, depth: depth + 1);
      if (recipe != null) return recipe;
    }
  } else if (value is Map<String, dynamic>) {
    if (_isRecipeType(value['@type'])) return value;
    for (final holder in _recipeHolders) {
      final recipe = _recipeIn(value[holder], depth: depth + 1);
      if (recipe != null) return recipe;
    }
  }
  return null;
}

/// Private helper: parse Microdata (schema.org/Recipe) from a DOM element.
Map<String, dynamic> _parseRecipeMicrodata(Element root) {
  final Map<String, dynamic> result = {};

  // 1) Titel: itemprop="name"
  final nameElem = root.querySelector('[itemprop="name"]');
  if (nameElem != null) {
    result['name'] = nameElem.text.trim();
  }

  // 2) Ingredients. One element can hold a whole group of lines separated by
  // <br>, which `text` would glue together. Landleyskok does that and puts both
  // the current and the older schema.org name on the element.
  var ingrElems = root.querySelectorAll('[itemprop="recipeIngredient"]');
  if (ingrElems.every((el) => el.text.trim().isEmpty)) {
    ingrElems = root.querySelectorAll('[itemprop="ingredients"]');
  }
  final ingredients = [
    for (final el in ingrElems) ..._linesSplitAtBreaks(el),
  ];
  result['recipeIngredient'] = ingredients;

  // 3) Instruktioner: alla itemprop="recipeInstructions"
  final instrElems = root.querySelectorAll('[itemprop="recipeInstructions"]');
  final instructions = <String>[];
  for (final el in instrElems) {
    // If the element contains <li>, <p> or <span> as children
    final subElems = stepBoxes(el);
    if (subElems.isEmpty) {
      final parentText = el.text.trim();
      if (parentText.isNotEmpty) {
        instructions.add(parentText);
      }
    } else {
      for (final sub in subElems) {
        final t = sub.text.trim();
        if (t.isNotEmpty) {
          instructions.add(t);
        }
      }
    }
  }
  result['recipeInstructions'] = instructions;

  // 4) Portioner: itemprop="recipeYield"
  final yieldElem = root.querySelector('[itemprop="recipeYield"]');
  if (yieldElem != null) {
    final written = yieldElem.text.trim();
    result['recipeYield'] = written.isEmpty
        ? (yieldElem.attributes['content']?.trim()).orEmpty()
        : written;
  }
  // The sanitizer takes the page's `<meta>` tags, and the yield is often one.
  if (result['recipeYield'] case null || '') {
    final portions = portionsOnOwnLine(
      pageLines(root).where((line) => !ingredients.contains(line)),
    );
    if (portions != null) result['recipeYield'] = '$portions';
  }

  // 5) Total tid: itemprop="totalTime"
  final timeElem = root.querySelector('[itemprop="totalTime"]');
  if (timeElem != null) {
    if (timeElem.attributes['content'] != null) {
      result['totalTime'] = timeElem.attributes['content']!.trim();
    } else {
      result['totalTime'] = timeElem.text.trim();
    }
  }

  // 6) Bild: itemprop="image"
  final imageElem = root.querySelector('[itemprop="image"]');
  if (imageElem != null) {
    if (imageElem.localName == 'img' && imageElem.attributes['src'] != null) {
      result['image'] = imageElem.attributes['src']!;
    } else if (imageElem.attributes['content'] != null) {
      result['image'] = imageElem.attributes['content']!;
    }
  }

  result['@type'] = 'Recipe';
  return result;
}

/// The text of [element] as lines, one per stretch between `<br>`s.
List<String> _linesSplitAtBreaks(Element element) {
  final lines = <String>[];
  final current = StringBuffer();
  void flush() {
    final line = current.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.isNotEmpty) lines.add(line);
    current.clear();
  }

  void walk(Node node) {
    for (final child in node.nodes) {
      if (child is Element && child.localName == 'br') {
        flush();
      } else if (child is Element) {
        walk(child);
      } else if (child is Text) {
        current.write(child.data);
      }
    }
  }

  walk(element);
  flush();
  return lines;
}

/// Flattens a schema.org `recipeInstructions` value into the step maps a
/// caller can read a `text` off.
///
/// The list may hold `HowToStep` maps, plain strings, or `HowToSection` maps
/// whose steps sit one level down in `itemListElement`. Arla.se serves the
/// last shape, and every reader that kept only maps carrying a top-level
/// `text` silently dropped every step on the page (BUT-2020).
///
/// A section's own `name` is a heading, not a step, so it is skipped when the
/// section carries a non-empty `itemListElement`. A section with an empty or
/// absent one is kept whole, because there is nothing to lift out and its own
/// `text` would otherwise be lost.
///
/// Any level may also be a lone object instead of a list: Dietdoctor serves
/// `recipeInstructions` as one `HowToSection`, and each of its `HowToStep`s
/// carries its text in one nested `HowToDirection`.
List<dynamic> flattenRecipeInstructions(dynamic value) {
  final entries = switch (value) {
    List() => value,
    Map() => [value],
    _ => const [],
  };

  final flattened = <dynamic>[];
  for (final entry in entries) {
    if (entry is! Map) {
      flattened.add(entry);
      continue;
    }

    final nested = entry['itemListElement'];
    if ((nested is List && nested.isNotEmpty) || nested is Map) {
      flattened.addAll(flattenRecipeInstructions(nested));
      continue;
    }

    flattened.add(entry);
  }
  return flattened;
}

/// The step texts of a `recipeInstructions` list: sections are flattened
/// first, a string is a step, and a map is a step by its `text`. A step that
/// carries only a `name` is read by that name, but a section's `name` is a
/// heading and never a step.
///
/// JSON-LD sits in a script block, where the HTML parser decodes no entities,
/// so a step's `&amp;` arrives verbatim and is decoded here.
List<String> recipeInstructionTexts(dynamic value) {
  final steps = <String>[];
  for (final entry in flattenRecipeInstructions(value)) {
    final text = switch (entry) {
      String() => entry,
      Map() => _stepText(entry),
      _ => null,
    };
    if (text == null) continue;
    final trimmed = decodeHtmlEntities(text).trim();
    if (trimmed.isNotEmpty) steps.add(trimmed);
  }
  return steps.length == 1 ? _splitAtNumbers(steps.single) : steps;
}

/// A whole method in one text with its own numbers ("… 1. Rör. 2. Grädda.
/// 3. Servera."), one step per number. Fewer than three numbers in order, or
/// one that opens no sentence, leaves the text as it is. What stands before
/// "1." is kept as a step of its own.
List<String> _splitAtNumbers(String text) {
  final numbers = <Match>[];
  for (final match in _stepNumber.allMatches(text)) {
    if (match[1] == '${numbers.length + 1}') numbers.add(match);
  }
  if (numbers.length < 3) return [text];
  return [
    text.substring(0, numbers.first.start),
    for (final (i, number) in numbers.indexed)
      text.substring(number.end, numbers.elementAtOrNull(i + 1)?.start),
  ].map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
}

final _stepNumber = RegExp(
  r'(?<=^|[.!?)]\s{0,3}|:\s{0,3}(?=1\.))(\d{1,2})\.\s*(?=\p{Lu})',
  unicode: true,
);

String? _stepText(Map<dynamic, dynamic> entry) {
  final text = entry['text'];
  if (text != null) return text is String ? text : null;
  if (_isSchemaType(entry['@type'], 'HowToSection')) return null;
  final name = entry['name'];
  return name is String ? name : null;
}

final _entityDecoder = HtmlUnescape();

/// Decodes HTML entities in text taken from JSON-LD, where the HTML parser
/// left them alone. A non-breaking space becomes a plain one, so the
/// ingredient reader sees "2 dl" whichever space the page used.
String decodeHtmlEntities(String text) =>
    _entityDecoder.convert(text).replaceAll('\u00A0', ' ');
