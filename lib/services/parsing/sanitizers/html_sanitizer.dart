import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/parsing/sanitizers/table_rows.dart';
import 'package:butlery/utils/recipe_scraper.dart';
import 'package:html_unescape/html_unescape.dart';

/// Security-focused HTML and content sanitizer.
///
/// Defence in depth, not the only barrier: `sanitize()`'s output is not
/// rendered as HTML anywhere — its one caller is `ParsingContext`, which
/// feeds recipe extraction. Keep that clause attached to any severity claim
/// written here; without it a finding about this file reads as live XSS.
///
/// Provides protection against:
/// - Script injection attempts
/// - Homoglyph attacks (Cyrillic/Latin confusion)
/// - Malformed HTML that could break parsing
/// - Suspicious URL patterns
class HtmlSanitizer {
  /// Singleton instance.
  static final HtmlSanitizer instance = HtmlSanitizer._();

  HtmlSanitizer._();

  /// Patterns that warrant rejecting content at the security gate instead
  /// of relying on `sanitize()` to silently strip them. `data:text/html`
  /// embeds executable URIs with no legitimate use in recipe content —
  /// always critical.
  static final _scriptPatterns = [
    RegExp(r'data:\s*text/html', caseSensitive: false),
  ];

  /// A value whose SCHEME is dangerous, tested in [sanitizeUrl] against the
  /// value it returns rather than the raw input.
  ///
  /// Anchored, because `sourceUrl` is also a free-text provenance field and
  /// "Kopierat från: Tårta med data: 3 ägg" is not a URL. The leading class
  /// is every C0 control plus space — what a browser's URL parser strips
  /// before reading the scheme.
  static final _dangerousSchemePattern = RegExp(
    r'^[\x00-\x20]*(?:javascript|data|vbscript):',
    caseSensitive: false,
  );

  /// Tab, CR and LF, which a browser's URL parser removes from ANYWHERE in
  /// the value, so `java<TAB>script:` is still a `javascript:` URL.
  static final _urlParserStrippedChars = RegExp(r'[\t\n\r]');

  /// Cap on how many `<script>` opening tags `check()` and `sanitize()` will
  /// individually classify (JSON-LD vs not) before falling back to a cheap
  /// default for the rest. Each classification parses an HTML fragment
  /// (`isJsonLdScriptOpeningTag`), and a page carrying hundreds of thousands
  /// of `<script type=…>` tags made that ~1s of main-isolate work — a
  /// reported-issue cap does not help, because the expensive call runs
  /// before the report/skip decision (BUT-2066).
  ///
  /// Measured 2026-09-11 against 9 real, live-fetched recipe pages (7
  /// Swedish recipe sites plus 2 international ones, raw HTTP GET, no JS
  /// execution): total `<script>` counts ranged 6-110, and the heaviest page
  /// (delish.com, US, ad-heavy) placed its own JSON-LD block as the 107th of
  /// its 110 script tags — genuinely late among a page's other scripts, not
  /// merely present. 1000 is ~9x that measured worst case.
  static const int _maxScriptTagsToClassify = 1000;

  /// Common Cyrillic homoglyphs that look like Latin characters.
  /// Maps Cyrillic character to Latin equivalent for detection.
  static const _cyrillicHomoglyphs = {
    '\u0430': 'a', // Cyrillic a
    '\u0435': 'e', // Cyrillic e
    '\u043E': 'o', // Cyrillic o
    '\u0440': 'p', // Cyrillic r (looks like p)
    '\u0441': 'c', // Cyrillic s (looks like c)
    '\u0443': 'y', // Cyrillic u (looks like y)
    '\u0445': 'x', // Cyrillic h (looks like x)
    '\u0410': 'A', // Cyrillic A
    '\u0412': 'B', // Cyrillic V (looks like B)
    '\u0415': 'E', // Cyrillic E
    '\u041A': 'K', // Cyrillic K
    '\u041C': 'M', // Cyrillic M
    '\u041D': 'H', // Cyrillic N (looks like H)
    '\u041E': 'O', // Cyrillic O
    '\u0420': 'P', // Cyrillic R (looks like P)
    '\u0421': 'C', // Cyrillic S (looks like C)
    '\u0422': 'T', // Cyrillic T
    '\u0425': 'X', // Cyrillic H (looks like X)
  };

  /// Result of sanitization check.
  ///
  /// `<script>` tags surface as a WARNING (not critical) so the security gate
  /// logs them without aborting the import. Critical would regress URL
  /// imports — real recipe sites carry analytics/ad scripts inline. JSON-LD
  /// structured data is exempted, since `sanitize()`'s `preserveWhen` keeps
  /// it for schema.org extraction.
  ///
  /// This half and that one must agree on WHICH tags are JSON-LD, or one
  /// warns about a tag the other keeps. Both call
  /// [isJsonLdScriptOpeningTag], and both hand it the opening tag as the
  /// source spells it — a shared predicate given different bytes still
  /// disagrees.
  SanitizationResult check(String content) {
    // Before the per-tag work below, not after: the script loop parses one
    // fragment per tag.
    if (content.length > 5000000) {
      return const SanitizationResult(
        isClean: false,
        issues: [
          SanitizationIssue(
            type: IssueType.excessiveLength,
            description: 'Content exceeds maximum safe length (5MB)',
            position: 0,
            severity: IssueSeverity.critical,
          ),
        ],
        hasCriticalIssues: true,
      );
    }

    final issues = <SanitizationIssue>[];

    // Check for critical script-injection patterns (data:text/html etc.)
    for (final pattern in _scriptPatterns) {
      final matches = pattern.allMatches(content);
      for (final match in matches) {
        issues.add(
          SanitizationIssue(
            type: IssueType.scriptInjection,
            description: 'Script injection pattern detected: ${match.group(0)}',
            position: match.start,
            severity: IssueSeverity.critical,
          ),
        );
      }
    }

    // Surface non-JSON-LD <script> tags as warnings. sanitize() still
    // strips them, but the warning lets callers audit/log instead of the
    // tags vanishing silently.
    //
    // Past _maxScriptTagsToClassify, stop and break out of the match
    // iterator entirely rather than merely capping how many issues get
    // reported. `allMatches` finds matches lazily as the loop advances, so
    // breaking here also stops the regex scan for further tags — not only
    // the per-tag isJsonLdScriptOpeningTag() fragment parse, which is the
    // expensive part (BUT-2066).
    var scriptTagsSeen = 0;
    for (final match in scriptOpeningTagPattern.allMatches(content)) {
      scriptTagsSeen++;
      if (scriptTagsSeen > _maxScriptTagsToClassify) {
        issues.add(
          SanitizationIssue(
            type: IssueType.scriptInjection,
            description:
                'Many script tags present (over $_maxScriptTagsToClassify) '
                '- stopped classifying individually',
            position: match.start,
            severity: IssueSeverity.warning,
          ),
        );
        break;
      }
      if (isJsonLdScriptOpeningTag(match.group(0)!)) continue;
      issues.add(
        SanitizationIssue(
          type: IssueType.scriptInjection,
          description:
              'Non-JSON-LD script tag present (will be stripped by sanitize)',
          position: match.start,
          severity: IssueSeverity.warning,
        ),
      );
    }

    // Check for homoglyphs
    final homoglyphResult = _detectHomoglyphs(content);
    if (homoglyphResult.hasHomoglyphs) {
      issues.add(
        SanitizationIssue(
          type: IssueType.homoglyph,
          description:
              'Homoglyph characters detected (${homoglyphResult.count} instances)',
          position: homoglyphResult.firstPosition ?? 0,
          severity: IssueSeverity.warning,
        ),
      );
    }

    // Check for null bytes
    if (content.contains('\x00')) {
      issues.add(
        SanitizationIssue(
          type: IssueType.nullByte,
          description: 'Null byte detected in content',
          position: content.indexOf('\x00'),
          severity: IssueSeverity.critical,
        ),
      );
    }

    return SanitizationResult(
      isClean:
          issues.isEmpty ||
          issues.every((i) => i.severity != IssueSeverity.critical),
      issues: issues,
      hasCriticalIssues: issues.any(
        (i) => i.severity == IssueSeverity.critical,
      ),
    );
  }

  /// Sanitize HTML content for safe parsing.
  ///
  /// Removes potentially dangerous elements while preserving recipe content.
  /// Tags to strip completely (tag + content).
  static const _dangerousBlockTags = [
    'script',
    'style',
    'iframe',
    'embed',
    'object',
    'svg',
  ];

  /// Tags to strip (self-closing or tag only, no block content).
  static const _dangerousSelfTags = ['base', 'link', 'input'];

  // Recipe calculators wrap real food in forms. Keep the contents, without
  // an action or controls. Keep recipe metadata but never HTTP directives.
  static final _formTags = RegExp(
    r'</?form(?=[\s/>])[^>]*>',
    caseSensitive: false,
  );
  static final _metaTags = RegExp(
    r'<meta(?=[\s/>])[^>]*>',
    caseSensitive: false,
  );
  static final _recipeMeta = RegExp(
    r'\s(?:itemprop|property|name)\s*=',
    caseSensitive: false,
  );
  static final _directive = RegExp(
    r'\shttp-equiv(?:\s|=|/|>)',
    caseSensitive: false,
  );

  String sanitize(String html) {
    // Size guard matching check()'s 5MB threshold
    if (html.length > 5000000) {
      return '';
    }

    var result = html;

    // State-machine approach for dangerous block tags (avoids ReDoS)
    for (final tag in _dangerousBlockTags) {
      result = _removeTagWithContent(
        result,
        tag,
        // Preserve <script type="application/ld+json"> (structured data).
        preserveWhen: tag == 'script' ? isJsonLdScriptOpeningTag : null,
      );
    }

    result = result.replaceAll(_formTags, '').replaceAllMapped(_metaTags, (
      match,
    ) {
      final tag = match[0]!;
      return _recipeMeta.hasMatch(tag) && !_directive.hasMatch(tag) ? tag : '';
    });

    // Remove dangerous self-closing/void tags
    for (final tag in _dangerousSelfTags) {
      result = result.replaceAll(
        // swedish-boundary-ok: HTML tag names are ASCII
        RegExp('<$tag\\b[^>]*/?>', caseSensitive: false),
        '',
      );
    }

    // Remove event handlers (onclick, onerror, etc.)
    result = result.replaceAll(
      RegExp('\\s+on\\w+\\s*=\\s*["\'][^"\']*["\']', caseSensitive: false),
      '',
    );
    result = result.replaceAll(
      RegExp(r'\s+on\w+\s*=\s*[^\s>]+', caseSensitive: false),
      '',
    );

    // Remove javascript: URLs
    result = result.replaceAll(
      RegExp(
        'href\\s*=\\s*["\']?\\s*javascript:[^"\'\\s>]*',
        caseSensitive: false,
      ),
      'href="#"',
    );

    // Remove null bytes
    result = result.replaceAll('\x00', '');

    // Normalize homoglyphs to Latin equivalents
    result = normalizeHomoglyphs(result);

    return result;
  }

  /// State-machine tag removal: finds opening tag, then scans for
  /// matching close tag. Avoids backtracking-prone regex on nested content.
  ///
  /// If [preserveWhen] is provided, tags whose opening tag matches the
  /// predicate are kept instead of removed (e.g. JSON-LD script blocks).
  static String _removeTagWithContent(
    String html,
    String tagName, {
    bool Function(String openingTag)? preserveWhen,
  }) {
    // swedish-boundary-ok: HTML tag names are ASCII
    final openPattern = RegExp('<$tagName\\b', caseSensitive: false);
    final lowerHtml = html.toLowerCase();
    final closeTag = '</$tagName>';
    final result = StringBuffer();
    var searchStart = 0;
    // Only meaningful when preserveWhen != null (the 'script' tag). Unlike
    // check()'s loop, this one cannot just break once the cap is hit — every
    // tag still needs a preserve-or-strip verdict so the rest of the
    // document is written out correctly. Past the cap the verdict defaults
    // to "strip", skipping the fragment parse that makes preserveWhen
    // expensive: over-stripping loses data, which is never a security
    // regression, so it is the safe default once a page carries far more
    // script tags than any real recipe page measured (BUT-2066, see
    // _maxScriptTagsToClassify).
    var preserveChecksDone = 0;

    while (searchStart < html.length) {
      final openMatch = openPattern.allMatches(html, searchStart).firstOrNull;
      if (openMatch == null) {
        result.write(html.substring(searchStart));
        break;
      }

      final absOpenStart = openMatch.start;
      final closeIdx = lowerHtml.indexOf(closeTag, absOpenStart);

      // Check if this tag should be preserved
      if (preserveWhen != null &&
          preserveChecksDone < _maxScriptTagsToClassify) {
        preserveChecksDone++;
        final tagEnd = html.indexOf('>', absOpenStart);
        if (tagEnd >= 0) {
          // ORIGINAL case, never `lowerHtml`. HTML named character
          // references are case-sensitive, so lowercasing can turn a
          // non-reference into one: `&PLUS;` resolves to nothing, `&plus;`
          // resolves to `+`. Handing the predicate a lowercased tag made it
          // answer about markup the page does not contain.
          final openingTag = html.substring(absOpenStart, tagEnd + 1);
          if (preserveWhen(openingTag)) {
            // Keep the entire block
            if (closeIdx >= 0) {
              result.write(
                html.substring(searchStart, closeIdx + closeTag.length),
              );
              searchStart = closeIdx + closeTag.length;
              continue;
            } else {
              result.write(html.substring(searchStart));
              break;
            }
          }
        }
      }

      // Write everything before the tag
      result.write(html.substring(searchStart, absOpenStart));

      if (closeIdx >= 0) {
        searchStart = closeIdx + closeTag.length;
      } else {
        // No close tag found — remove rest of content after open tag
        break;
      }
    }

    return result.toString();
  }

  /// Sanitize a URL for safe use.
  ///
  /// The scheme check runs on the value this returns, after every rewrite:
  /// a check on the input would pass `java\x00script:`, a Cyrillic
  /// `jаvascript:` or a leading U+00A0 (which `trim` removes), and the
  /// rewrites would then hand back a clean `javascript:`. Null bytes go
  /// before `trim`, so a null cannot shield whitespace from it.
  String sanitizeUrl(String url) {
    final result = normalizeHomoglyphs(url.replaceAll('\x00', '').trim());

    if (_dangerousSchemePattern.hasMatch(
      result.replaceAll(_urlParserStrippedChars, ''),
    )) {
      AppLogger.warning('HtmlSanitizer: Blocked suspicious URL: $url');
      return '';
    }

    return result;
  }

  /// Sanitize text content (not HTML).
  ///
  /// Use this for recipe text fields like title, ingredients, instructions.
  String sanitizeText(String text) {
    var result = text;

    // Remove null bytes
    result = result.replaceAll('\x00', '');

    // Normalize homoglyphs
    result = normalizeHomoglyphs(result);

    // Remove control characters except newlines and tabs
    result = result.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '');

    return result;
  }

  /// Normalize homoglyph characters to their Latin equivalents.
  String normalizeHomoglyphs(String text) {
    var result = text;
    for (final entry in _cyrillicHomoglyphs.entries) {
      result = result.replaceAll(entry.key, entry.value);
    }
    return result;
  }

  /// Detect homoglyph characters in text.
  _HomoglyphResult _detectHomoglyphs(String text) {
    var count = 0;
    int? firstPosition;

    for (var i = 0; i < text.length; i++) {
      if (_cyrillicHomoglyphs.containsKey(text[i])) {
        count++;
        firstPosition ??= i;
      }
    }

    return _HomoglyphResult(
      hasHomoglyphs: count > 0,
      count: count,
      firstPosition: firstPosition,
    );
  }

  /// Check if content looks like it might be a recipe.
  ///
  /// Returns false for obvious non-recipe content like error pages.
  bool looksLikeRecipeContent(String content) {
    final lowerContent = content.toLowerCase();

    // Check for common recipe indicators
    final recipeIndicators = [
      'ingredient',
      'ingrediens',
      'portion',
      'servings',
      'instructions',
      'gör så här',
      'tillagning',
      'recept',
      'recipe',
      'minuter',
      'minutes',
      'timmar',
      'hours',
    ];

    var indicatorCount = 0;
    for (final indicator in recipeIndicators) {
      if (lowerContent.contains(indicator)) {
        indicatorCount++;
      }
    }

    // At least 2 indicators suggest recipe content
    return indicatorCount >= 2;
  }

  /// Check if content is likely an error page.
  /// Uses contextual patterns to avoid false positives with quantities
  /// like "500 g mjöl" or "400 ml vatten".
  bool looksLikeErrorPage(String content) {
    // If it looks like recipe content, it's not an error page
    if (looksLikeRecipeContent(content)) return false;

    final lowerContent = content.toLowerCase();

    // Contextual error patterns (require error-related context)
    final errorPatterns = [
      RegExp(r'\b(error|http|status)\s*:?\s*404\b'),
      RegExp(r'\bnot\s+found\b'),
      RegExp(r'\bpage\s+not\s+found\b'),
      RegExp(r'\b(error|http|status)\s*:?\s*500\b'),
      RegExp(r'\binternal\s+server\s+error\b'),
      RegExp(r'\bsidan\s+kunde\s+inte\s+hittas\b'),
      RegExp(r'\baccess\s+denied\b'),
      RegExp(r'\bforbidden\b'),
      RegExp(r'\b(error|http|status)\s*:?\s*403\b'),
    ];

    for (final pattern in errorPatterns) {
      if (pattern.hasMatch(lowerContent)) {
        return true;
      }
    }

    return false;
  }

  static final _htmlUnescape = HtmlUnescape();

  static final _scriptPattern = RegExp(
    r'<script\b[^<]*(?:(?!<\/script>)<[^<]*)*<\/script>',
    caseSensitive: false,
  );
  static final _stylePattern = RegExp(
    r'<style\b[^<]*(?:(?!<\/style>)<[^<]*)*<\/style>',
    caseSensitive: false,
  );
  static final _blockElementPattern = RegExp(
    r'<(?:br|p|div|li|tr|dt|h[1-6])[^>]*>',
    caseSensitive: false,
  );

  /// An amount and its food in cells of their own: "2 dlgrädde" names no food.
  static final _cellPattern = RegExp(
    r'<(?:td|th|dd)(?:\s[^>]*)?>',
    caseSensitive: false,
  );

  /// "vikt < 200 g" opens no tag, and what follows it is text.
  static final _tagPattern = RegExp(r'<[a-z/!?][^>]*>', caseSensitive: false);
  static final _tabPattern = RegExp(r'\t+');
  static final _multiSpacePattern = RegExp(r' +');
  static final _excessNewlinePattern = RegExp(r'\n{3,}');

  /// Strip HTML to plain text with entity decoding and whitespace normalization.
  ///
  /// Removes script/style blocks, replaces block elements with newlines,
  /// strips remaining tags, decodes HTML entities, and normalizes whitespace.
  static String stripToPlainText(String html) {
    var text = html
        .replaceAll(_scriptPattern, '')
        .replaceAll(_stylePattern, '');

    text = joinAmountCells(text);

    text = text
        .replaceAll(_blockElementPattern, '\n')
        .replaceAll(_cellPattern, ' ');
    text = text.replaceAll(_tagPattern, '');
    text = _htmlUnescape.convert(text);

    return text
        .replaceAll(_tabPattern, ' ')
        .replaceAll(_multiSpacePattern, ' ')
        .replaceAll(_excessNewlinePattern, '\n\n')
        .trim();
  }
}

/// Result of homoglyph detection.
class _HomoglyphResult {
  final bool hasHomoglyphs;
  final int count;
  final int? firstPosition;

  const _HomoglyphResult({
    required this.hasHomoglyphs,
    required this.count,
    this.firstPosition,
  });
}

/// Result of content sanitization check.
class SanitizationResult {
  /// Whether the content is clean enough to process.
  final bool isClean;

  /// List of issues found.
  final List<SanitizationIssue> issues;

  /// Whether critical security issues were found.
  final bool hasCriticalIssues;

  const SanitizationResult({
    required this.isClean,
    required this.issues,
    required this.hasCriticalIssues,
  });

  @override
  String toString() =>
      'SanitizationResult(clean: $isClean, '
      'issues: ${issues.length}, critical: $hasCriticalIssues)';
}

/// A specific sanitization issue found in content.
class SanitizationIssue {
  /// Type of issue.
  final IssueType type;

  /// Human-readable description.
  final String description;

  /// Position in content where issue was found.
  final int position;

  /// Severity level.
  final IssueSeverity severity;

  const SanitizationIssue({
    required this.type,
    required this.description,
    required this.position,
    required this.severity,
  });

  @override
  String toString() => 'SanitizationIssue($type at $position: $description)';
}

/// Types of sanitization issues.
enum IssueType {
  /// Script injection attempt.
  scriptInjection,

  /// Homoglyph character (Cyrillic/Latin confusion).
  homoglyph,

  /// Null byte in content.
  nullByte,

  /// Content exceeds safe length.
  excessiveLength,

  /// Suspicious URL pattern.
  suspiciousUrl,
}

/// Severity levels for sanitization issues.
enum IssueSeverity {
  /// Informational, no action needed.
  info,

  /// Warning, content may be suspicious.
  warning,

  /// Critical, content should be rejected.
  critical,
}
