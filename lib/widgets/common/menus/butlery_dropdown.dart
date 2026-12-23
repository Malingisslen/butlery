// lib/widgets/common/menus/butlery_dropdown.dart

part of 'butlery_menu.dart';

/// A form field that picks one of [options]. The closed field looks like every
/// other field; the list opens in a white box directly under it, the chosen
/// row in light green with a check (U-15).
class ButleryDropdown<T> extends StatefulWidget {
  const ButleryDropdown({
    required this.options,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.hint,
    this.label,
    this.validator,
    this.autovalidateMode,
    this.errorText,
    this.dense = false,
    this.closedShowsSubtitle = false,
    super.key,
  });

  final List<ButleryDropdownOption<T>> options;
  final T? value;

  /// Null disables the field.
  final ValueChanged<T>? onChanged;
  final String? hint;

  /// The visible label above the box, drawn as a text field's is.
  final String? label;

  /// Runs inside a Form, as a text field's validator does.
  final String? Function(T?)? validator;
  final AutovalidateMode? autovalidateMode;

  /// An error set from outside the Form, in the error line under the box.
  final String? errorText;

  /// A tighter box, for a field inside a card or a rule row.
  final bool dense;

  /// The closed field shows the second line too, for a choice that is
  /// recognised by it, such as a list by its item count.
  final bool closedShowsSubtitle;

  /// Names the field for a screen reader, since the chosen value alone does
  /// not.
  final String semanticLabel;

  @override
  State<ButleryDropdown<T>> createState() => _ButleryDropdownState<T>();
}

class _ButleryDropdownState<T> extends State<ButleryDropdown<T>> {
  final LayerLink _link = LayerLink();

  /// The open list, a route of its own so that back closes it and nothing
  /// under it: a page's own leave guard is never asked.
  _DropdownRoute<T>? _route;

  Future<void> _open(BuildContext fieldContext, FormFieldState<T> state) async {
    if (_route != null) return;
    final box = fieldContext.findRenderObject()! as RenderBox;
    final navigator = Navigator.of(fieldContext);
    final route = _DropdownRoute<T>(
      link: _link,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      options: widget.options,
      selected: state.value,
      semanticLabel: widget.semanticLabel,
      barrierLabel: MaterialLocalizations.of(
        fieldContext,
      ).modalBarrierDismissLabel,
      themes: InheritedTheme.capture(
        from: fieldContext,
        to: navigator.context,
      ),
    );
    _route = route;
    final picked = await navigator.push(route);
    _route = null;
    final value = picked?.value;
    if (picked == null || value == null || !mounted) return;
    state.didChange(value);
    widget.onChanged?.call(value);
  }

  @override
  void dispose() {
    final route = _route;
    if (route != null) {
      // The navigator may not be changed while the tree is being torn down.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    super.dispose();
  }

  ButleryDropdownOption<T>? _optionFor(T? value) {
    for (final o in widget.options) {
      if (!o.header && o.value == value) return o;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final field = FormField<T>(
      // initialValue is read once; a new value rebuilds the field.
      key: ValueKey<T?>(widget.value),
      initialValue: widget.value,
      validator: widget.validator,
      autovalidateMode: widget.autovalidateMode,
      enabled: widget.onChanged != null,
      builder: _field,
    );
    return Semantics(
      label: widget.semanticLabel,
      child: widget.label == null
          ? field
          : LabeledField(label: widget.label, child: field),
    );
  }

  Widget _field(FormFieldState<T> state) {
    final context = state.context;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final enabled = widget.onChanged != null;
    final chosen = _optionFor(state.value);
    final error =
        state.errorText ?? (widget.validator == null ? widget.errorText : null);
    final textStyle = AppTextStyles.bodyMedium.copyWith(
      color: enabled ? cs.onSurface : AppModeColors.textDisabled(cs.brightness),
    );
    final closed = DefaultTextStyle.merge(
      style: textStyle,
      child: Row(
        children: [
          Expanded(
            child: chosen == null
                ? Text(
                    widget.hint.orEmpty(),
                    style: textStyle.merge(
                      theme.inputDecorationTheme.hintStyle,
                    ),
                    overflow: TextOverflow.ellipsis,
                  )
                : _OptionRow<T>(
                    option: chosen,
                    compact: !widget.closedShowsSubtitle,
                  ),
          ),
          const SizedBox(width: AppDimensions.space8),
          ButleryIcon(
            ButleryIcons.chevronDown,
            color: enabled
                ? cs.onSurfaceVariant
                : AppModeColors.textDisabled(cs.brightness),
          ),
        ],
      ),
    );
    return CompositedTransformTarget(
      link: _link,
      child: Builder(
        builder: (fieldContext) => ButleryControlFocus(
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              onTap: enabled ? () => _open(fieldContext, state) : null,
              borderRadius: BorderRadius.circular(AppDimensions.radiusField),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.minTouchTarget,
                ),
                child: InputDecorator(
                  decoration: InputDecoration(
                    isDense: widget.dense,
                    enabled: enabled,
                    error: error == null ? null : FieldErrorLine(error),
                  ).applyDefaults(theme.inputDecorationTheme),
                  child: closed,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The open list, under the field, or over it when there is no room under.
class _DropdownRoute<T> extends PopupRoute<ButleryDropdownOption<T>> {
  _DropdownRoute({
    required this.link,
    required this.anchor,
    required this.options,
    required this.selected,
    required this.semanticLabel,
    required this.barrierLabel,
    required this.themes,
  });

  static const double _maxMenuHeight = 320;
  static const double _menuGap = 4;
  static const double _shadowAlpha = 0.3;

  final LayerLink link;
  final Rect anchor;
  final List<ButleryDropdownOption<T>> options;
  final T? selected;
  final String semanticLabel;
  final CapturedThemes themes;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => AppMotion.fast;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    final below =
        media.size.height -
        media.viewInsets.bottom -
        media.padding.bottom -
        anchor.bottom -
        _menuGap;
    final above = anchor.top - media.padding.top - _menuGap;
    final wanted = math.min(
      _maxMenuHeight,
      options.length * AppDimensions.minTouchTarget,
    );
    final up = below < wanted && above > below;
    final room = math.max(
      AppDimensions.minTouchTarget,
      math.min(_maxMenuHeight, up ? above : below),
    );
    return themes.wrap(
      Builder(
        builder: (context) {
          final brightness = Theme.of(context).brightness;
          return Align(
            alignment: Alignment.topLeft,
            child: CompositedTransformFollower(
              link: link,
              showWhenUnlinked: false,
              targetAnchor: up ? Alignment.topLeft : Alignment.bottomLeft,
              followerAnchor: up ? Alignment.bottomLeft : Alignment.topLeft,
              offset: Offset(0, up ? -_menuGap : _menuGap),
              child: Semantics(
                scopesRoute: true,
                namesRoute: true,
                explicitChildNodes: true,
                label: semanticLabel,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: room),
                  child: SizedBox(
                    width: anchor.width,
                    child: Material(
                      color: context.modeColors.surfaceCard,
                      surfaceTintColor: Colors.transparent,
                      shadowColor: InputThemes.fieldShadowInk(
                        brightness,
                      ).withValues(alpha: _shadowAlpha),
                      elevation: AppDimensions.elevationHigh,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusField,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final o in options)
                              _DropdownRow<T>(
                                option: o,
                                selected: !o.header && o.value == selected,
                                onTap: o.header
                                    ? null
                                    : () => Navigator.of(context).pop(o),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(opacity: animation, child: child);
}

/// One row of the open list.
class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final ButleryDropdownOption<T> option;
  final bool selected;

  /// Null for a heading.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Dark mode's selected container is the list's own colour, so the chosen
    // row takes the page colour there.
    final fill = cs.brightness == Brightness.dark
        ? cs.surface
        : cs.primaryContainer;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space16,
          vertical: AppDimensions.space8,
        ),
        child: DefaultTextStyle.merge(
          style: (selected ? AppTextStyles.bodyBold : AppTextStyles.bodyMedium)
              .copyWith(color: cs.onSurface),
          child: Row(
            children: [
              Expanded(child: _OptionRow<T>(option: option)),
              if (selected)
                ExcludeSemantics(
                  child: ButleryIcon(
                    ButleryIcons.check,
                    color: cs.onSurface,
                    size: AppDimensions.iconSizeM,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (onTap == null) return Semantics(header: true, child: row);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: ButleryControlFocus(
        child: Material(
          color: selected ? fill : Colors.transparent,
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(onTap: onTap, child: row),
          ),
        ),
      ),
    );
  }
}
