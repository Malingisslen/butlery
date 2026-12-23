// lib/widgets/common/input/portion_scaler.dart

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:butlery/core/utils/haptics.dart';
import 'package:butlery/core/utils/animation_utils.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';
import 'package:butlery/widgets/common/input/portion_scaler_ui.dart';
import 'package:butlery/theme/app_motion.dart';

/// Smart portion scaler with ingredient scaling and unit conversion
/// This widget provides portion scaling functionality with support for both
/// Swedish and American units, automatic unit detection, and conversion capabilities.
class PortionScaler extends StatefulWidget {
  final int originalPortions;
  final List<String> originalIngredients;

  /// BUT-444: when provided (from `Recipe.structuredIngredients`), scaling
  /// uses the persisted amounts instead of re-parsing the strings. Optional
  /// so string-only callers (e.g. the edit view, which scales the user's
  /// actual ingredient text) keep the v1 path.
  final List<RecipeIngredient>? structuredIngredients;

  final Function(int newPortions, List<String> scaledIngredients)
  onPortionChanged;
  final int minPortions;
  final int maxPortions;

  /// BUT-1322: initially-selected target portions (e.g. the household-size
  /// default). Null keeps the pre-BUT-1322 behaviour: start at
  /// [originalPortions]. Scaling always uses [originalPortions] as the base.
  final int? initialPortions;

  /// Draws the steppers' buttons smaller; their hit area stays 48 dp.
  final bool compact;

  /// R-50: minus, "4 port." and plus in one soft box, with no label of its
  /// own, for a caller that already names the row.
  final bool boxed;

  const PortionScaler({
    super.key,
    required this.originalPortions,
    required this.originalIngredients,
    this.structuredIngredients,
    required this.onPortionChanged,
    this.minPortions = 1,
    this.maxPortions = 20,
    this.initialPortions,
    this.compact = false,
    this.boxed = false,
  });

  @override
  State<PortionScaler> createState() => _PortionScalerState();
}

class _PortionScalerState extends State<PortionScaler>
    with SingleTickerProviderStateMixin {
  late int _currentPortions;
  late List<String> _scaledIngredients;
  late AnimationController _animationController;
  late Animation<double> _scaleAnimation;
  late final CurvedAnimation _scaleCurve;
  bool _convertToSwedish = false;
  bool _hasAmericanUnits = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _currentPortions = widget.initialPortions ?? widget.originalPortions;
    _scaledIngredients = _scale(_currentPortions);
    _hasAmericanUnits = PortionScalerLogic.detectAmericanUnits(
      widget.originalIngredients,
    );

    _animationController = AnimationController(
      duration: AppMotion.micro,
      vsync: this,
    );
    _scaleCurve = CurvedAnimation(
      parent: _animationController,
      curve: AppMotion.curve,
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.1).animate(_scaleCurve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = !AnimationUtils.shouldAnimate(context);
  }

  @override
  void didUpdateWidget(PortionScaler oldWidget) {
    super.didUpdateWidget(oldWidget);
    // An edited recipe hands down new ingredients; the old amounts and the
    // unit detection must not survive it.
    if (!listEquals(
          widget.originalIngredients,
          oldWidget.originalIngredients,
        ) ||
        !listEquals(
          widget.structuredIngredients,
          oldWidget.structuredIngredients,
        ) ||
        widget.originalPortions != oldWidget.originalPortions) {
      setState(() {
        _hasAmericanUnits = PortionScalerLogic.detectAmericanUnits(
          widget.originalIngredients,
        );
        _scaledIngredients = _scale(_currentPortions);
      });
    }
    // BUT-1515: on a cold deep-link the profile is null at init, so the parent
    // seeds initialPortions from recipe.portions; when the profile loads it
    // pushes the household-scaled target down as a NEW initialPortions. Without
    // this re-sync the stepper would keep showing the stale boot value while the
    // ingredient rows already display the household-scaled amounts, and the next
    // +/- tap would step from the stale number. Only react to an actual
    // initialPortions change (not a local stepper edit, which leaves the widget
    // field untouched), and don't echo onPortionChanged back — the parent
    // already holds this value and rescaled the rows itself.
    final target = widget.initialPortions ?? widget.originalPortions;
    if (widget.initialPortions != oldWidget.initialPortions &&
        target != _currentPortions) {
      setState(() {
        _currentPortions = target;
        _scaledIngredients = _scale(target);
      });
    }
  }

  @override
  void dispose() {
    _scaleCurve.dispose();
    _animationController.dispose();
    super.dispose();
  }

  void _updatePortions(int newPortions) {
    if (newPortions < widget.minPortions || newPortions > widget.maxPortions) {
      return;
    }

    if (mounted) {
      setState(() {
        _currentPortions = newPortions;
        _scaledIngredients = _scale(newPortions);
      });
    }

    // Skip animation when reduced motion is enabled
    if (!_reduceMotion) {
      _animationController.forward().then((_) {
        _animationController.reverse();
      });
    }

    AppHaptics.light();
    widget.onPortionChanged(_currentPortions, _scaledIngredients);
  }

  void _toggleUnitConversion() {
    if (mounted) {
      setState(() {
        _convertToSwedish = !_convertToSwedish;
        _scaledIngredients = _scale(_currentPortions);
      });
    }

    AppHaptics.medium();
    widget.onPortionChanged(_currentPortions, _scaledIngredients);
  }

  List<String> _scale(int newPortions) {
    final structured = widget.structuredIngredients;
    if (structured != null) {
      return PortionScalerLogic.scaleEntries(
        structured,
        widget.originalPortions,
        newPortions,
        _convertToSwedish,
      );
    }
    return PortionScalerLogic.scaleIngredients(
      widget.originalIngredients,
      widget.originalPortions,
      newPortions,
      _convertToSwedish,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PortionScalerUI.buildScaler(
      context: context,
      currentPortions: _currentPortions,
      originalPortions: widget.originalPortions,
      convertToSwedish: _convertToSwedish,
      hasAmericanUnits: _hasAmericanUnits,
      minPortions: widget.minPortions,
      maxPortions: widget.maxPortions,
      scaleAnimation: _scaleAnimation,
      onUpdatePortions: _updatePortions,
      onToggleUnitConversion: _toggleUnitConversion,
      compact: widget.compact,
      boxed: widget.boxed,
    );
  }
}
