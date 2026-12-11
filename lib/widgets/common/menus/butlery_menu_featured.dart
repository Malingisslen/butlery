// lib/widgets/common/menus/butlery_menu_featured.dart

part of 'butlery_menu.dart';

/// The row of [ButleryMenuChoice.featured] buttons on top of a menu. It is a
/// bare entry, not a [PopupMenuItem], whose semantics would merge the buttons
/// into one node.
class _FeaturedRow<T> extends PopupMenuEntry<T> {
  const _FeaturedRow({required this.choices});

  final List<ButleryMenuChoice<T>> choices;

  @override
  double get height => AppDimensions.minTouchTarget;

  @override
  bool represents(T? value) => false;

  @override
  State<_FeaturedRow<T>> createState() => _FeaturedRowState<T>();
}

class _FeaturedRowState<T> extends State<_FeaturedRow<T>> {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space8,
        vertical: AppDimensions.space4,
      ),
      child: Row(
        children: [
          for (final c in widget.choices)
            Expanded(child: _FeaturedChoice<T>(choice: c)),
        ],
      ),
    );
  }
}

/// A [ButleryMenuChoice.featured] button: the icon over the label, 48 dp or
/// more to hit. Pops the menu with the choice's value.
class _FeaturedChoice<T> extends StatelessWidget {
  const _FeaturedChoice({required this.choice});

  final ButleryMenuChoice<T> choice;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ButleryTapTarget(
      key: choice.itemKey,
      semanticLabel: choice.label,
      borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      onTap: () => Navigator.of(context).pop(choice.value),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space4,
          vertical: AppDimensions.space8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (choice.icon != null)
              ButleryIcon(choice.icon!, size: AppDimensions.iconSizeM),
            const SizedBox(height: AppDimensions.space4),
            ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  choice.featuredLabel ?? choice.label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.labelSmall.copyWith(color: cs.onSurface),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
