import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart'
    show ServiceLocator;
import 'package:butlery/services/ingredients/name_slip.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:flutter/material.dart';

/// "Menade du mjölk?" under an ingredient row whose food looks misspelled,
/// with Byt and Behåll. The row itself is never changed without a press,
/// since the allergen check reads it (mockup approved by Malin 2026-12-24).
///
/// It asks when the person leaves a row they have changed: not while they
/// type, and not about a row they never touched.
class IngredientSlipHint extends StatefulWidget {
  const IngredientSlipHint({
    required this.controller,
    required this.onChanged,
    required this.child,
    super.key,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  /// The row with the field for [controller].
  final Widget child;

  @override
  State<IngredientSlipHint> createState() => _IngredientSlipHintState();
}

class _IngredientSlipHintState extends State<IngredientSlipHint> {
  String? _textAtFocus;
  ({String text, int at, String typed, String name})? _question;

  /// The row "Behåll" was pressed for.
  String? _kept;

  void _onFocusChange(bool focused) {
    final text = widget.controller.text;
    if (focused) {
      _textAtFocus = text;
      return;
    }
    if (text == _textAtFocus || text == _kept) return;
    final known = ServiceLocator.tryGet<IngredientRegistryService>();
    final slip = known == null
        ? null
        : NameSlip(known: known.allIngredients).wordIn(text);
    setState(() {
      _question = slip == null
          ? null
          : (text: text, at: slip.at, typed: slip.typed, name: slip.name);
    });
  }

  void _swap() {
    final question = _question!;
    final capital = question.typed[0] != question.typed[0].toLowerCase();
    final name = capital
        ? question.name[0].toUpperCase() + question.name.substring(1)
        : question.name;
    final text = question.text.replaceRange(
      question.at,
      question.at + question.typed.length,
      name,
    );
    setState(() => _question = null);
    widget.controller.text = text;
    widget.onChanged(text);
  }

  void _keep() => setState(() {
    _kept = _question!.text;
    _question = null;
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: _onFocusChange,
          child: widget.child,
        ),
        // Rows are told apart by their place, so a removed or moved row can
        // leave its question here: it is shown only for the text it is about.
        ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final question = _question;
            return question == null || question.text != widget.controller.text
                ? const SizedBox.shrink()
                : _questionRow(context, question.name);
          },
        ),
      ],
    );
  }

  Widget _questionRow(BuildContext context, String name) {
    final l10n = context.l10n;
    return Semantics(
      container: true,
      liveRegion: true,
      explicitChildNodes: true,
      child: Padding(
        // In line with the row's text, past its drag handle.
        padding: const EdgeInsetsDirectional.only(start: AppDimensions.space32),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              l10n.ingredientSlipQuestion(name),
              style: AppTextStyles.bodyMedium.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ButleryTextButton(
                  label: l10n.recipeDiffSwap,
                  dense: true,
                  onPressed: _swap,
                ),
                ButleryTextButton(
                  label: l10n.ingredientSlipKeep,
                  dense: true,
                  onPressed: _keep,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
