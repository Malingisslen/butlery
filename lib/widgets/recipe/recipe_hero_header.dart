// lib/widgets/recipe/recipe_hero_header.dart
//
// The recipe page's head: the category and title in white on the photo, or on
// a dark green area (R-55, R-58). Once it has scrolled away
// the title stands in the bar.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_opacity.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/navigation/adaptive_navigation.dart';

/// Paper and ink are the same in both modes (see [RecipeHeroButton]), because
/// the head is a photo or a dark area, not the theme's surface.
TextStyle _titleStyle(ColorScheme cs) =>
    AppTextStyles.headlineMedium.copyWith(color: cs.onPrimary, height: 1.12);

TextStyle _categoryStyle(ColorScheme cs) => AppTextStyles.labelSmallBold
    .copyWith(color: cs.onPrimary, letterSpacing: 1.2);

/// Room the camera button takes at the bottom end.
const double _cameraSpace = AppDimensions.minTouchTarget + AppDimensions.space8;

/// The bar's expanded height: 200 on a phone. On a wide screen a photo takes a
/// share of the height and the dark area at most 200 (R-63). Taller when large
/// text needs it.
double recipeHeroHeight(
  BuildContext context, {
  required String title,
  required String category,
  required bool hasCamera,
  required bool hasPhoto,
}) {
  final media = MediaQuery.of(context);
  final share = media.size.height * 0.3;
  final base = Breakpoints.isMobile(context)
      ? 200.0
      : (hasPhoto ? share : math.min(200.0, share));
  final cs = Theme.of(context).colorScheme;
  final width = math.max(
    0.0,
    media.size.width -
        (useNavigationRail(media.size) ? ButleryNavigationRail.width : 0) -
        2 * AppDimensions.space16 -
        (hasCamera ? _cameraSpace : 0),
  );
  double measure(String text, TextStyle style, {TextScaler? scaler}) {
    if (text.isEmpty) return 0;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler ?? media.textScaler,
    )..layout(maxWidth: width);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  // As WholeWordText draws it.
  final fitted = wordFitScale(context, title, _titleStyle(cs), width);
  final words =
      measure(category.toUpperCase(), _categoryStyle(cs)) +
      measure(
        title,
        _titleStyle(cs),
        scaler: fitted == null ? null : TextScaler.linear(fitted),
      );
  return math.max(
    base,
    kToolbarHeight + words + AppDimensions.space32 + AppDimensions.space8,
  );
}

/// The bar's `flexibleSpace`: [photo] (or the dark area), the words on it and
/// the [camera].
class RecipeHeroHeader extends StatelessWidget {
  const RecipeHeroHeader({
    required this.title,
    required this.category,
    this.photo,
    this.camera,
    super.key,
  });

  static const areaKey = ValueKey('recipe-hero-area');

  final String title;
  final String category;
  final Widget? photo;
  final Widget? camera;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settings = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final range = settings == null
        ? 0.0
        : settings.maxExtent - settings.minExtent;
    final shown = range <= 0
        ? 1.0
        : ((settings!.currentExtent - settings.minExtent) / range).clamp(
            0.0,
            1.0,
          );
    final head = FadeTransition(
      opacity: AlwaysStoppedAnimation(shown),
      // The head keeps its full height and slides under the bar, so the words
      // are never squeezed.
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: settings?.maxExtent,
          maxHeight: settings?.maxExtent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              photo ?? ColoredBox(key: areaKey, color: cs.primary),
              if (photo != null)
                // Darkens the foot of the photo so white words can be read on
                // any picture.
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.2, 0.55, 1],
                        colors: [
                          cs.primary.withAlpha(0),
                          cs.primary.withValues(alpha: AppOpacity.onInk60),
                          cs.primary,
                        ],
                      ),
                    ),
                  ),
                ),
              PositionedDirectional(
                start: AppDimensions.space16,
                end:
                    AppDimensions.space16 + (camera == null ? 0 : _cameraSpace),
                bottom: AppDimensions.space16,
                child: IgnorePointer(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (category.isNotEmpty)
                        Text(
                          category.toUpperCase(),
                          semanticsLabel: category,
                          style: _categoryStyle(cs),
                        ),
                      Semantics(
                        header: true,
                        headingLevel: 1,
                        child: WholeWordText(title, style: _titleStyle(cs)),
                      ),
                    ],
                  ),
                ),
              ),
              if (camera != null)
                PositionedDirectional(
                  end: AppDimensions.space8,
                  bottom: AppDimensions.space8,
                  child: camera!,
                ),
            ],
          ),
        ),
      ),
    );
    // White clock and battery while the head is behind them; the collapsed
    // bar is back on the surface and takes the theme's. The region is always
    // there, so scrolling never rebuilds the photo or the camera.
    final onSurfaceBar = Theme.of(context).brightness == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: shown < 0.5 ? onSurfaceBar : SystemUiOverlayStyle.light,
      child: head,
    );
  }
}

/// The bar's `title`: the recipe's name once the head has scrolled away.
class RecipeCollapsedTitle extends StatelessWidget {
  const RecipeCollapsedTitle({required this.title, super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final collapsed =
        settings != null &&
        settings.currentExtent <= settings.minExtent + AppDimensions.space8;
    if (!collapsed) return const SizedBox.shrink();
    return Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.titleBold.copyWith(
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}
