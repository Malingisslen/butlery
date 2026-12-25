import 'dart:async';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_field_reader.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_text.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/recurring_day_rules/fixed_day_apply.dart';
import 'package:butlery/viewmodels/recurring_day_rules/recurring_day_rule_store.dart';

/// "Fasta dagar" (BUT-2490): the field, the table and the cell sheet share this
/// model. Reading the text is the services' work; this only orders it.
class RecurringDayRulesViewModel extends BaseViewModel with ErrorHandlingMixin {
  /// [store] decides whose rules these are; without one it is the signed-in
  /// user's own. [group] makes a saved cell carry the phrase "anpassad kost"
  /// and its allergen keys as `need`, never the allergen words.
  RecurringDayRulesViewModel({
    RecurringDayRuleStore? store,
    OwnProfileReader? reader,
    OwnProfileEditor? editor,
    LexiconProvider? lexiconProvider,
    this.group = false,
  }) : _store = store ?? ProfileRuleStore(reader: reader, editor: editor),
       _lexiconProvider =
           lexiconProvider ?? ServiceLocator.get<LexiconProvider>() {
    _store.addListener(notifyListeners);
    unawaited(_ensureLexicon());
  }

  final RecurringDayRuleStore _store;
  final LexiconProvider _lexiconProvider;
  final bool group;

  /// False for a member reading their group's rules: every write is refused.
  bool get canEdit => _store.canEdit;

  List<RecurringDayRule> get rules => _store.rules;

  /// Null until loaded; a label then shows the raw text.
  Lexicon? get lexicon => _lexicon;
  Lexicon? _lexicon;

  RecurringDayRule? ruleAt(DayOfWeek day, MealSlot meal) {
    final id = RecurringDayRule.idFor(day, meal);
    for (final rule in rules) {
      if (rule.id == id) return rule;
    }
    return null;
  }

  Future<Lexicon?> _ensureLexicon() async {
    if (_lexicon?.isComplete ?? false) return _lexicon;
    try {
      _lexicon = await _lexiconProvider.load();
    } on Object {
      // The raw text still shows, and the next save tries again.
    }
    notifyListeners();
    return _lexicon;
  }

  /// How [text] reads in a [meal] cell, for the sheet's live hints.
  FixedDayReading? reading(String text, MealSlot meal, {Set<String>? need}) {
    final lexicon = _lexicon;
    if (lexicon == null) return null;
    return FixedDayReader.read(text, meal, lexicon, need: need ?? const {});
  }

  /// Saves what the field says.
  Future<FixedDayApply> applyField(String input) async {
    final lexicon = await _ensureLexicon();
    final split = FixedDayFieldReader.read(input);
    final issues = <FixedDayIssue>[
      if (split.cells.isEmpty)
        for (final s in split.noDay) FixedDayIssue(FixedDayFault.noDay, s),
    ];
    final built = <RecurringDayRule>[];
    final words = <String>[...split.noDay];
    if (lexicon != null) {
      for (final cell in split.cells.entries) {
        final parts = cell.key.split('-');
        final day = DayOfWeek.values[int.parse(parts[0]) - 1];
        final meal = MealSlot.values.byName(parts[1]);
        final r = _build(day, meal, cell.value, lexicon, const {});
        if (r.issue != null) issues.add(r.issue!);
        if (r.rule != null) built.add(r.rule!);
        words.addAll(r.words);
      }
    }
    return _commit(built, issues, lexicon, words);
  }

  /// Saves one cell from the sheet. [need] is the allergen keys picked there.
  Future<FixedDayApply> saveCell(
    DayOfWeek day,
    MealSlot meal,
    String text, {
    Set<String> need = const {},
  }) async {
    final lexicon = await _ensureLexicon();
    if (lexicon == null) return _commit(const [], const [], null, const []);
    final r = _build(day, meal, text, lexicon, need);
    return _commit(
      [if (r.rule != null) r.rule!],
      [if (r.issue != null) r.issue!],
      lexicon,
      r.words,
    );
  }

  ({RecurringDayRule? rule, FixedDayIssue? issue, List<String> words}) _build(
    DayOfWeek day,
    MealSlot meal,
    String raw,
    Lexicon lexicon,
    Set<String> need,
  ) {
    final text = FixedDayText.normalize(raw);
    final r = FixedDayReader.read(text, meal, lexicon, need: need);
    FixedDayIssue? issue;
    if (!r.isOk) {
      issue = FixedDayIssue(
        FixedDayFault.of(r.outcome),
        r.isUnsafe ? (r.unclearWord ?? text) : text,
        meantDiet: r.meantDiet,
      );
    }
    final saved = group
        ? FixedDayReader.groupLabel(r, lexicon)
        : WishSlips.applyTo(text, r.slips);
    if (issue == null && !FixedDayText.isValid(saved)) {
      issue = FixedDayIssue(FixedDayFault.nothingUnderstood, text);
    }
    if (issue != null) return (rule: null, issue: issue, words: const []);
    final keys = r.constraint.allergenFree.toList()..sort();
    return (
      rule: RecurringDayRule(
        day: day,
        meal: meal,
        text: saved,
        need: group ? keys : const [],
      ),
      issue: null,
      words: r.notUnderstood,
    );
  }

  Future<FixedDayApply> _commit(
    List<RecurringDayRule> built,
    List<FixedDayIssue> issues,
    Lexicon? lexicon,
    List<String> words,
  ) async {
    final before = rules;
    if (lexicon == null) {
      setError(AppLocale.current.recurringRuleSaveFailed);
      return FixedDayApply(saved: false, before: before);
    }
    if (issues.isNotEmpty || built.isEmpty) {
      return FixedDayApply(saved: false, issues: issues, before: before);
    }
    List<RecurringDayRule>? next = before;
    for (final rule in built) {
      next = RecurringDayRules.upsert(next!, rule);
      if (next == null) {
        setError(
          AppLocale.current.recurringRuleLimit(RecurringDayRules.maxRules),
        );
        return FixedDayApply(saved: false, before: before);
      }
    }
    final ok = await restore(next!);
    return FixedDayApply(
      saved: ok,
      notUnderstood: ok ? words : const [],
      before: before,
    );
  }

  Future<bool> setPaused(RecurringDayRule rule, bool paused) async {
    final next = RecurringDayRules.upsert(
      rules,
      rule.copyWith(paused: paused),
    );
    if (next == null) {
      setError(AppLocale.current.recurringRuleSaveFailed);
      return false;
    }
    return restore(next);
  }

  Future<bool> deleteCell(RecurringDayRule rule) =>
      restore(RecurringDayRules.remove(rules, rule.id));

  /// Writes [next] over the stored list; also the undo of every change.
  Future<bool> restore(List<RecurringDayRule> next) async {
    clearError();
    if (!canEdit) {
      setError(AppLocale.current.recurringRuleSaveFailed);
      return false;
    }
    final saved = await safeExecute(
      () => _store.write(next),
      operationName: 'Save recurring day rules',
      defaultValue: false,
    );
    if (isDisposed) return saved ?? false;
    if (saved != true) {
      setError(AppLocale.current.recurringRuleSaveFailed);
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    _store.removeListener(notifyListeners);
    _store.dispose();
    super.dispose();
  }
}
