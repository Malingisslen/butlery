// lib/widgets/common/menus/butlery_menu_sheet.dart

part of 'butlery_menu.dart';

class _MenuSheet<T> extends StatelessWidget {
  const _MenuSheet({required this.choices, required this.semanticLabel});

  final List<ButleryMenuChoice<T>> choices;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final featured = choices.where((c) => c.featured).toList();
    final groups = <List<ButleryMenuChoice<T>>>[];
    for (final c in choices.where((c) => !c.featured)) {
      if (groups.isEmpty || c.dividerBefore) groups.add([]);
      groups.last.add(c);
    }
    final cards = <Widget>[
      if (featured.isNotEmpty)
        ButleryRowGroup(
          onCard: true,
          rows: [ButleryFullBleed(child: _FeaturedRow<T>(choices: featured))],
        ),
      for (final group in groups)
        ButleryRowGroup(
          onCard: true,
          rows: [for (final c in group) _MenuRow<T>(choice: c)],
        ),
    ];
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space16,
          0,
          AppDimensions.space16,
          AppDimensions.space16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppDimensions.space8,
          children: cards,
        ),
      ),
    );
  }
}

/// One choice as a row in the sheet.
class _MenuRow<T> extends StatelessWidget with ButleryFullBleedRow {
  _MenuRow({required this.choice}) : super(key: choice.itemKey);

  final ButleryMenuChoice<T> choice;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = choice;
    final textColour = !c.enabled
        ? AppModeColors.textDisabled(cs.brightness)
        : c.danger
        ? cs.error
        : cs.onSurface;
    final glyphColour = !c.enabled
        ? AppModeColors.textDisabled(cs.brightness)
        : c.danger
        ? cs.error
        : c.iconColor ?? cs.onSurface;
    return Semantics(
      container: true,
      button: true,
      enabled: c.enabled,
      selected: c.selected ? true : null,
      child: ButleryControlFocus(
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            onTap: c.enabled ? () => Navigator.of(context).pop(c.value) : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space16,
                  vertical: AppDimensions.space8,
                ),
                child: Row(
                  children: [
                    if (c.icon != null) ...[
                      ButleryIcon(c.icon!, color: glyphColour),
                      const SizedBox(width: AppDimensions.space12),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.label,
                            style:
                                (c.selected
                                        ? AppTextStyles.bodyBold
                                        : AppTextStyles.bodyMedium)
                                    .copyWith(
                                      color: textColour,
                                      fontFeatures: c.tabularFigures
                                          ? const [FontFeature.tabularFigures()]
                                          : null,
                                    ),
                          ),
                          if (c.subtitle != null)
                            Text(
                              c.subtitle!,
                              style: AppTextStyles.captionBase.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (c.trailingIcon != null) ...[
                      const SizedBox(width: AppDimensions.space8),
                      ButleryIcon(
                        c.trailingIcon!,
                        size: AppDimensions.iconSizeM,
                        color: cs.onSurface,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
