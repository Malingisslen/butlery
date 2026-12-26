import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';

/// Whether a line is food and nothing but what a row says of it: how much
/// ("lite", "en näve"), how it is prepared, what it is for (BUT-2699). Asked
/// where no heading says that a list stands here, so a dish or a sentence that
/// only names food is a no.
abstract final class BareFoodRow {
  /// "Lite räkor", "Räkor (skalade)", "Hackade nötter", "räkor att toppa
  /// med", "räkor, 200 g", "Garnering: räkor".
  static bool matches(String line) {
    final text = _withoutLabel(
      line
          .replaceAll(_spaces, ' ')
          .trim()
          .toLowerCase()
          .replaceFirst(_bullet, ''),
    ).replaceFirst(_endMarks, '').trim();
    if (text.isEmpty || IngredientRowJudge.opensOnVerb(text)) return false;
    if (PageTextRows.isOnlyFood(text)) return true;
    final inner = _allInParentheses.firstMatch(text)?.group(1);
    if (inner != null) return PageTextRows.isOnlyFood(inner);
    final outside = text
        .replaceAll(_parenthesis, ' ')
        .replaceAll(_spaces, ' ')
        .trim()
        .replaceFirst(_amountLast, '');
    final whatFor = _whatFor.firstMatch(outside);
    final food =
        (whatFor == null
                ? outside
                : outside.substring(0, whatFor.start).replaceAll(_cooked, ' '))
            .split(_parts)
            .map(
              (part) => part
                  .replaceAll(_saidOfFood, ' ')
                  .trim()
                  .replaceFirst(_amountFirst, '')
                  .trim(),
            )
            .where((part) => part.isNotEmpty)
            .toList();
    return food.isNotEmpty &&
        food.every(
          (part) => PageTextRows.isOnlyFood(part.replaceAll(_spaces, ' ')),
        );
  }

  /// Whether [line] opens on food and then says more of it: "blandade nötter
  /// som hasselnötter och mandel som du hackar själv". "Smöret smälts, och …"
  /// does not.
  static bool opensOnFood(String line) {
    final start = opening(line);
    return start != line.trim() && matches(start);
  }

  /// What stands before the first comma, "som", "om", "när" or "så".
  static String opening(String line) => line.trim().split(_goesOn).first;

  static final _goesOn = RegExp(r',\s|\s(?:som|om|när|så)\s');

  /// "Garnering: räkor" is the food after the label. Only labels that are part
  /// headings: "Allergener: mjölk" states what the dish holds and is no row
  /// (BUT-2609).
  static String _withoutLabel(String text) {
    final label = _labelled.firstMatch(text);
    if (label == null) return text;
    final word = label.group(1)!.trim();
    return word == 'valfritt' || RecipeSectionDetector.isSectionHeader(word)
        ? label.group(2)!
        : text;
  }

  static final _labelled = RegExp(r'^([^:]+):\s+(\S.*)$');
  static final _bullet = RegExp(r'^[•*·▢☐□✓✔➤►–-]\s*');
  static final _endMarks = RegExp(r'(?<![.,;!*])[.,;!*]+$');
  static final _parenthesis = RegExp(r'\([^()]*\)');
  static final _allInParentheses = RegExp(r'^\(([^()]+)\)$');
  static final _spaces = RegExp(r'\s+');
  static final _parts = RegExp(r'\s*[,/+&]\s*|\s(?:och|eller|samt)\s');

  static final _amountLast = RegExp(
    r'(?:,|\s-|:)?\s*(?:ca\.?\s*|cirka\s*)?(?:(?<!\d)\d+(?:[.,/-]\d+)?|[½¼¾⅓⅔⅛])\s*'
    r'(?:dl|cl|ml|l|liter|kg|hg|g|gram|msk|tsk|krm|st|burk|pkt|paket|förp|'
    r'påse|klyfta|klyftor|nypa|näve|knippe)$',
  );

  /// "3 dl vetemjöl", "två dl grädde", "en halv liter mjölk".
  static final _amountFirst = RegExp(
    r'^(?:(?:ca\.?|cirka|c:a|à)\s*)?'
    r'(?:\d+(?:[.,/-]\d+)?|[½¼¾⅓⅔⅛]|en\shalv|ett\shalvt|en|ett|två|tre|fyra|'
    r'fem|sex)\s*(?:(?:dl|cl|ml|l|liter|kg|hg|g|gram|msk|tsk|krm|st|burk|pkt|'
    r'paket|förp|påse|klyfta|klyftor|nypa|näve|knippe)(?=\s)|(?=\s))',
  );

  /// Left out of [_saidOfFood], since "Stekt lax" is a dish. "Stekta räkor
  /// till garnering" is not.
  static final _cooked = RegExp(
    r'(?<!\p{L})(?:stekt|grillad|bakad|ugnsbakad)[ae]?(?!\p{L})',
    unicode: true,
  );

  static final _whatFor = RegExp(
    r',?\s(?:till|för|att|vid\sbehov|efter\s(?:smak|behag)|så\sdet\sräcker)'
    r'(?:\s.*)?$',
  );

  static final _saidOfFood = RegExp(
    r'(?<!\p{L})(?:några|lite|litet|gärna|ev\.?|eventuellt|valfria?|valfritt|'
    r'extra|mer|ett\spar|en\s(?:näve|nypa|klick|skvätt|bit)|massor\sav|'
    r'rejält\smed|'
    r'blandade?|blandat|(?:fin|grov|upp|ny|rums)?(?:rivet|rivna?|riven|hackade?|hackat|skalade?|'
    r'skalat|skivade?|skivat|strimlade?|strimlat|vispade?|vispat|kokta?|'
    r'rökta?|skuren|skuret|skurna|tärnade?|tärnat|krossade?|krossat|malen|'
    r'malet|malda?|pressade?|pressat|färska?|färskt|frysta?|tinade?|tinat|'
    r'torkade?|torkat|rostade?|rostat|smälta?|varma?|varmt|kalla?|kallt|'
    r'rensade?|rensat|urkärnade?))(?!\p{L})',
    unicode: true,
  );
}
