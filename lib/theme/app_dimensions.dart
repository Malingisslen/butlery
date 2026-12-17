/// Dimension system providing unified spacing, sizing, and layout constants.

import 'package:flutter/material.dart';
import 'package:butlery/core/responsive/breakpoints.dart';

/// Central repository for spatial and sizing constants.
class AppDimensions {
  /// Private constructor to prevent instantiation of utility class
  AppDimensions._();

  // ── Canonical design-system foundation ──────────────────────────────────
  // Source: the frozen design system's tokens.json (`space`), design freeze
  // 04f7f59. These are the only spatial values the design system defines.
  // Everything else in this file is app-local and is either an alias of one
  // of these or is retired by a later migration package.

  /// The canonical spacing scale: six steps, nothing between them.
  static const double space4 = 4.0;
  static const double space8 = 8.0;
  static const double space12 = 12.0;
  static const double space16 = 16.0;
  static const double space24 = 24.0;
  static const double space32 = 32.0;

  /// The page's side margin (tokens.json space.layoutMargin).
  static const double layoutMargin = 16.0;

  /// The page's side margin for [context].
  static double layoutMarginOf(BuildContext context) => layoutMargin;

  /// The canonical radius scale.
  /// sharp 0 — editorial surfaces (tables, calendar, step cards)
  /// knob 2 — the wordmark's saffron knob and thin bars/indicators
  /// control 8 — buttons, fields, trays
  /// card 12 — cards and sheets
  /// pill 999 — chips, avatars, status pills
  /// Source: tokens.json space.radius and $radiusNote. The scale is
  /// exhaustive: "0 · 2 · 8 · 12 · 999 plus kryssrutans 6" (specFrameRadius).
  static const double radiusSharp = 0.0;
  static const double radiusKnob = 2.0;
  static const double radiusControl = 8.0;
  static const double radiusCard = 12.0;
  static const double radiusPill = 999.0;

  /// The checkbox's locked radius. Not a step in the radius scale but
  /// control geometry: tokens.json controls.checkbox.radius = 6 (B-37).
  static const double checkboxRadius = 6.0;

  /// The focus ring: 2 px wide, drawn 3 px outside the control
  /// (tokens.json:155-160, semantic.focusRing width/offset). The colour is
  /// AppModeColors.focusRing: ink on light, paper on dark, never saffron.
  static const double focusRingWidth = 2.0;
  static const double focusRingOffset = 3.0;

  // ── App-local values ────────────────────────────────────────────────────

  /// Extra small spacing (4px) - matches original spacingXs
  static const double spacingXs = 4.0;

  /// Small spacing (8px) - matches original spacingSm
  static const double spacingSm = 8.0;

  /// Medium spacing (16px) - matches original spacingMd
  static const double spacingMd = 16.0;

  /// Large spacing (24px) - matches original spacingLg
  static const double spacingLg = 24.0;

  /// Extra large spacing (32px) - matches original spacingXl
  static const double spacingXl = 32.0;

  /// Extra extra large spacing (48px) - matches original spacingXxl
  static const double spacingXxl = 48.0;

  /// Spacing is the six steps of tokens.json space.scale (4/8/12/16/24/32,
  /// tokens.json:468-475) and nothing between them. Package 7 retired the
  /// off-scale spacings (2, 3, 6, 10, 14, 20 and 80); the guard in
  /// test/architecture/p7_type_and_space_scale_test.dart keeps them out.
  static const double spacingM = spacingSm; // Alias for 8px
  static const double spacingL = (spacingSm + spacingXs); // 12px (8+4)
  static const double spacingXxxl = spacingLg; // Alias for 24px

  /// Small padding (8px)
  static const double paddingS = 8.0;

  /// Medium padding (12px)
  static const double paddingM = 12.0;

  /// Large padding (16px)
  static const double paddingL = 16.0;

  /// Medium margin (8px)
  static const double marginM = 8.0;

  /// Low elevation (matching original AppTheme)
  static const double elevationLow = 2.0;

  /// Medium elevation (matching original AppTheme)
  static const double elevationMedium = 4.0;

  /// High elevation (matching original AppTheme)
  static const double elevationHigh = 8.0;

  /// Maximum elevation (12dp)
  static const double elevationMax = 12.0;

  /// Standard button height (matching original AppTheme)
  static const double buttonHeight = 56.0;

  /// Small icon size
  static const double iconSizeS = 16.0;

  /// Medium icon size
  static const double iconSizeM = 20.0;

  /// Large icon size
  static const double iconSizeL = 24.0;

  /// Extra large icon size
  static const double iconSizeXl = 32.0;

  /// Extra extra large icon size
  static const double iconSizeXxl = 48.0;

  /// Hero icon size (72px)
  static const double iconSizeHero = 72.0;

  /// Action icon size (20px)
  static const double iconSizeAction = 20.0;

  /// Display icon size (alias)
  static const double iconSizeDisplay = iconSizeXl;

  /// Info icon size (alias)
  static const double iconSizeInfo = iconSizeM;

  /// Extra small icon size (12px)
  static const double iconSizeXs = 12.0;

  /// The star before a recipe's rating in a meta line, on a card and in a row.
  static const double ratingStarSize = 13.0;

  /// Space under the last row of a long list so the floating action button
  /// never covers it.
  static const double fabClearance = 96.0;

  /// A day cell on the draft card: 2 px at the sides, 6 px above and below.
  static const double dayCellPaddingH = 2.0;
  static const double dayCellPaddingV = 6.0;

  /// Icon size 14px
  static const double iconSize14 = 14.0;

  /// Icon size 18px
  static const double iconSize18 = 18.0;

  /// Icon size 28px
  static const double iconSize28 = 28.0;

  /// Extra extra extra large icon size (64px)
  static const double iconSizeXXXl = 64.0;

  /// Thin stroke width (0.5px)
  static const double strokeWidth05 = 0.5;

  /// Standard stroke width (2px)
  static const double strokeWidth2 = 2.0;

  /// Standard dot size (8px)
  static const double dotSize = 8.0;

  /// Large minimum height (200px)
  static const double minHeightLarge = 200.0;

  /// Empty state icon size (alias)
  static const double iconSizeEmptyState = iconSizeXl;

  // Removed redundant numeric aliases - use semantic names instead

  /// Extra small avatar size (24px)
  static const double avatarSizeXs = 24.0;

  /// Small/Medium avatar size (32px)
  static const double avatarSizeM = 32.0;

  /// Medium avatar size (alias)
  static const double avatarSizeMedium = avatarSizeM;

  /// Large avatar size (48px)
  static const double avatarSizeLg = 48.0;

  /// Extra large avatar size (64px)
  static const double avatarSizeXl = 64.0;

  /// Thumbnail image size
  static const double imageSizeThumbnail = 80.0;

  /// Recipe card image height
  static const double recipeImageHeight = 160.0;

  /// Thumbnail large size
  static const double thumbnailLargeSize = 120.0;

  /// Image height medium
  static const double imageHeightMedium = 160.0;

  /// Image size large (300px)
  static const double imageSizeLarge = 300.0;

  /// Image size card
  static const double imageSizeCard = 150.0;

  /// Image size hero
  static const double imageSizeHero = 400.0;

  // Card Dimensions
  /// Small card width (160px)
  static const double cardWidthSmall = 160.0;

  /// Small card image height (100px)
  static const double cardImageHeightSmall = 100.0;

  // Spinner/Progress Indicators
  /// Small spinner size (20px)
  static const double spinnerSizeSmall = 20.0;

  /// Medium spinner size (30px)
  static const double spinnerSizeMedium = 30.0;

  // Dialog Constraints
  /// Small dialog max width (300px)
  static const double dialogMaxWidthSmall = 300.0;

  /// Medium dialog max width (500px)
  static const double dialogMaxWidthMedium = 500.0;

  /// Large dialog max width (700px)
  static const double dialogMaxWidthLarge = 700.0;

  /// Widest the admin sign-in column grows.
  static const double adminSignInMaxWidth = 360.0;

  /// Widest the "heard" caption of the voice assistant grows.
  static const double voiceHeardChipMaxWidth = 220.0;

  /// Widest a photo or recipe attachment grows inside a chat message.
  static const double messageAttachmentMaxWidth = 250.0;

  /// Widest a poll grows inside a chat message.
  static const double messagePollMaxWidth = 280.0;

  /// Small dialog max height (400px)
  static const double dialogMaxHeightSmall = 400.0;

  /// Medium dialog max height (600px)
  static const double dialogMaxHeightMedium = 600.0;

  /// Large dialog max height (800px)
  static const double dialogMaxHeightLarge = 800.0;

  /// Tallest a modal sheet may grow, as a fraction of the screen height
  /// above the keyboard.
  static const double sheetMaxHeightFraction = 0.9;

  /// Minimum touch target size (Material Design requirement)
  static const double minTouchTarget = 48.0;

  /// Drawn height of a button and of a text field, as the sketch draws them
  /// (B-62). The 48 dp touch target (B-03) is kept by padding the hit area,
  /// not by drawing the control that tall.
  static const double controlVisualHeight = 40.0;
  static const double fieldVisualPaddingY = 8.0;

  /// Drawn height of a text tab with its bar, as the sketch draws a tab row.
  /// The tab is laid out [minTouchTarget] tall; the part above the drawn tab
  /// is hit area only, so the touch target stays 48 dp (B-03).
  static const double underlineTabHeight = 42.0;

  /// Hit area added above and below a drawn field to reach [minTouchTarget].
  static const double fieldTapPad = 4.0;

  /// Feedback FAB stacks above other bottom-anchored FABs (shopping /
  /// menu / add views) so it stays reachable even when those are present.
  static const double feedbackFabBottomOffset = 208.0;

  /// Thin border width
  static const double borderWidthThin = 0.5;

  /// Standard border width
  static const double borderWidthStandard = 1.0;

  /// Thick border width
  static const double borderWidthThick = 2.0;

  /// An outlined edge: secondary button, chosen chip, a field in error
  /// (tokens.json controls.lines.outlinedEdge).
  static const double borderWidthOutlinedEdge = 1.5;

  /// Underlines and overlines (tokens.json controls.lines.emphasis).
  static const double borderWidthEmphasis = 2.0;

  /// The side edge of a notice or a quote (controls.lines.accentEdge).
  static const double borderWidthAccentEdge = 3.0;

  /// The heavy edge of a chosen or warned row (controls.lines.marker).
  static const double borderWidthMarker = 4.0;

  /// Snackbar duration (3000ms)
  static const Duration snackbarDuration = Duration(milliseconds: 3000);

  /// How long typing must pause before work that walks every saved recipe
  /// starts.
  static const Duration inputDebounce = Duration(milliseconds: 400);

  /// Thumbnail height (80px)
  static const double heightThumbnail = 80.0;

  /// Medium container height (100px)
  static const double heightMedium = 100.0;

  /// Large container height (120px)
  static const double heightLarge = 120.0;

  /// Extra large container height (200px)
  static const double heightXLarge = 200.0;

  /// Grid aspect ratio for recipe cards
  static const double gridAspectRatio = 0.75;

  /// Standard screen padding
  static const EdgeInsets screenPadding = EdgeInsets.all(paddingL);

  /// Medium padding (12px) - Alias
  static const double paddingMd = paddingM;

  /// List item padding
  static const EdgeInsets listItemPadding = EdgeInsets.all(paddingM);

  /// Section padding
  static const EdgeInsets sectionPadding = EdgeInsets.all(paddingL);

  /// All-around padding variants (used)
  static const EdgeInsets paddingAll4 = EdgeInsets.all(space4);
  static const EdgeInsets paddingAll8 = EdgeInsets.all(spacingSm);
  static const EdgeInsets paddingAll12 = EdgeInsets.all(paddingM);
  static const EdgeInsets paddingAll16 = EdgeInsets.all(spacingMd);
  static const EdgeInsets paddingAll32 = EdgeInsets.all(spacingXl);

  /// Horizontal-only padding (used)
  static const EdgeInsets paddingHorizontal8 = EdgeInsets.symmetric(
    horizontal: spacingSm,
  );

  /// Vertical-only padding (used)
  static const EdgeInsets paddingVertical4 = EdgeInsets.symmetric(
    vertical: spacingXs,
  );
  static const EdgeInsets paddingVertical8 = EdgeInsets.symmetric(
    vertical: spacingSm,
  );
  static const EdgeInsets paddingVertical16 = EdgeInsets.symmetric(
    vertical: spacingMd,
  );

  /// Symmetric padding combinations (used)
  static const EdgeInsets paddingSymmetric4x8 = EdgeInsets.symmetric(
    horizontal: spacingSm,
    vertical: spacingXs,
  );
  static const EdgeInsets paddingSymmetric12x8 = EdgeInsets.symmetric(
    horizontal: spacingSm,
    vertical: paddingM,
  );
  static const EdgeInsets paddingSymmetric16x8 = EdgeInsets.symmetric(
    horizontal: spacingMd,
    vertical: spacingSm,
  );
  static const EdgeInsets paddingSymmetric16x12 = EdgeInsets.symmetric(
    horizontal: spacingMd,
    vertical: paddingM,
  );
  static const EdgeInsets paddingSymmetric16x4 = EdgeInsets.symmetric(
    horizontal: spacingMd,
    vertical: spacingXs,
  );
  static const EdgeInsets paddingSymmetric4x12 = EdgeInsets.symmetric(
    horizontal: spacingXs,
    vertical: paddingM,
  );

  /// Locked control geometry, not a step on the spacing scale.
  static const double badgePaddingY = 2.0;
  static const double badgePaddingX = 7.0;
  static const EdgeInsets badgePadding = EdgeInsets.symmetric(
    horizontal: badgePaddingX,
    vertical: badgePaddingY,
  );

  /// Locked control
  /// geometry, not a step on the spacing scale.
  static const EdgeInsets chipCompactInFieldPadding = EdgeInsets.symmetric(
    horizontal: 11,
    vertical: 6,
  );

  /// Bottom navigation geometry: the icon,
  /// the label and the marker slot stack with `gap:2px`, and the saffron
  /// marker under the chosen label is `height:3px;border-radius:2px`.
  /// A drawn line thickness and a drawn component gap, not spacing steps.
  static const double bottomNavStackGap = 2.0;
  static const double bottomNavMarkerThickness = 3.0;

  /// The home glyph is drawn larger than the other destinations' (Malin's
  /// designlab choice 2026-10-17); every destination's glyph sits in a slot
  /// of [bottomNavIconSlot] so the labels stay on one line.
  static const double bottomNavHomeIconSize = 27.0;
  static const double bottomNavIconSlot = 28.0;

  /// The drawn height of a section band.
  static const double sectionBandHeight = 42.0;

  /// The gap between two blocks of the recipe editor's form.
  static const double formBlockGap = 42.0;

  /// The drawn size of the compact portion stepper's buttons; the hit area
  /// stays [minTouchTarget].
  static const double compactStepperButton = 30.0;

  /// The plus glyph in the saffron button (designlab choice 2026-10-23).
  static const double bottomNavAddIconSize = 30.0;

  /// Drawn component geometry.
  static const double topBarSecondaryGap = 2.0;

  static const EdgeInsets statusPillPadding = EdgeInsets.symmetric(
    horizontal: 9,
    vertical: 3,
  );

  /// Emoji glyph sizes. An emoji is a picture, not text, so it takes no
  /// type role; each size is named here instead of written at the call
  /// site (package 7 test plan for P7-U02). Inline matches body medium (14),
  /// the poll mark body (16), and the picker's tap targets title (22).
  static const double emojiGlyphInline = 14.0;
  static const double emojiGlyphBody = 16.0;
  static const double emojiGlyphPicker = 22.0;

  /// Only-directional padding (used)
  static const EdgeInsets paddingOnlyTop4 = EdgeInsets.only(top: spacingXs);
  static const EdgeInsets paddingOnlyTop8 = EdgeInsets.only(top: spacingSm);
  static const EdgeInsets paddingOnlyTop12 = EdgeInsets.only(top: paddingM);
  static const EdgeInsets paddingOnlyTop16 = EdgeInsets.only(top: spacingMd);
  static const EdgeInsets paddingOnlyTop24 = EdgeInsets.only(top: spacingLg);
  static const EdgeInsets paddingOnlyBottom4 = EdgeInsets.only(
    bottom: spacingXs,
  );
  static const EdgeInsets paddingOnlyBottom8 = EdgeInsets.only(
    bottom: spacingSm,
  );
  static const EdgeInsets paddingOnlyBottom12 = EdgeInsets.only(
    bottom: paddingM,
  );
  static const EdgeInsets paddingOnlyBottom16 = EdgeInsets.only(
    bottom: spacingMd,
  );
  static const EdgeInsets paddingOnlyBottom24 = EdgeInsets.only(
    bottom: spacingLg,
  );

  /// Directional EdgeInsets for RTL support — flips in Arabic/Hebrew layouts.
  /// BUT-565: replaced legacy `paddingOnlyLeft/Right{8,16}` constants —
  /// `paddingOnlyLeft16`, `paddingOnlyRight8`, `paddingOnlyRight16` had zero
  /// usages; only `paddingOnlyLeft8` was live and migrated to `paddingOnlyStart8`.
  static const EdgeInsetsDirectional paddingOnlyStart8 =
      EdgeInsetsDirectional.only(start: spacingSm);
  static const EdgeInsetsDirectional marginDirectionalOnlyStart8 =
      EdgeInsetsDirectional.only(start: spacingSm);
  static const EdgeInsetsDirectional marginDirectionalOnlyEnd8 =
      EdgeInsetsDirectional.only(end: spacingSm);

  /// Height 40px (1 usage)
  static const double height40 = 40.0;

  /// Width 12px (3 usages)
  static const double width12 = 12.0;

  /// Divider height
  static const double dividerHeight = 1.0;

  /// Width of the list beside the chosen item on a tablet in landscape
  /// (BUT-723 mockup).
  static const double detailPaneListWidth = 400.0;

  /// Button width (standard)
  static const double buttonWidth = 120.0;

  /// Extra large buttons width
  static const double buttonWidthXLarge = 280.0;

  /// Optimal button size for mobile recipe grid (prevents text wrapping)
  static const double gridButtonSize = 160.0;

  /// Spacing between grid buttons
  static const double gridButtonSpacing = 24.0;

  /// Spacing between grid rows
  static const double gridRowSpacing = 20.0;

  /// Get responsive spacing based on screen size
  /// Automatically scales spacing:
  /// - Mobile: base value
  /// - Tablet: base * 1.25
  /// - Desktop: base * 1.5
  /// Example:
  /// ```dart
  /// final padding = AppDimensions.responsiveSpacing(context, spacingMd);
  /// // Mobile: 16px, Tablet: 20px, Desktop: 24px
  /// ```
  static double responsiveSpacing(BuildContext context, double base) {
    return Breakpoints.valueFor(
      context: context,
      mobile: base,
      tablet: base * 1.25,
      desktop: base * 1.5,
    );
  }

  /// Get responsive icon size based on screen size
  /// Example:
  /// ```dart
  /// final iconSize = AppDimensions.responsiveIconSize(context, iconSizeL);
  /// // Mobile: 24px, Tablet: 27.6px, Desktop: 30px
  /// ```
  static double responsiveIconSize(BuildContext context, double base) {
    return Breakpoints.valueFor(
      context: context,
      mobile: base,
      tablet: base * 1.15,
      desktop: base * 1.25,
    );
  }

  /// Get responsive content padding (horizontal screen padding)
  /// Returns EdgeInsets for screen content:
  /// - Mobile: 16px
  /// - Tablet: 24px
  /// - Desktop: 32px
  static EdgeInsets responsiveContentPadding(BuildContext context) {
    final padding = Breakpoints.valueFor(
      context: context,
      mobile: spacingMd,
      tablet: spacingLg,
      desktop: spacingXl,
    );
    return EdgeInsets.all(padding);
  }

  /// Get responsive horizontal padding only
  /// Useful for list items and cards that need horizontal padding
  static EdgeInsets responsiveHorizontalPadding(BuildContext context) {
    final padding = Breakpoints.valueFor(
      context: context,
      mobile: spacingMd,
      tablet: spacingLg,
      desktop: spacingXl,
    );
    return EdgeInsets.symmetric(horizontal: padding);
  }

  /// Get responsive grid spacing based on screen size
  /// Returns spacing for grid layouts:
  /// - Mobile: 16px
  /// - Tablet: 20px
  /// - Desktop: 24px
  static double responsiveGridSpacing(BuildContext context) {
    return Breakpoints.valueFor(
      context: context,
      mobile: spacingMd,
      tablet: spacingLg - spacingXs,
      desktop: spacingLg,
    );
  }

  /// Below this screen width a recipe grid drops to a single column.
  ///
  /// Measured, and it is the TITLE ROW that decides it, not the photo: on a
  /// 280dp screen a two-column tile leaves that row 48 logical pixels, while
  /// the visibility icon and the favourite button alone need 52 — so the row
  /// overflowed by 4 pixels at NORMAL text size, before the title had a
  /// character in it. One column gives the card the full width and the
  /// question does not arise (BUT-1911).
  static const double recipeGridMinTwoColumnWidth = 300.0;

  /// How many recipe cards sit side by side.
  ///
  /// Lives here rather than in the view so the widget test can build its grid
  /// from the SAME rule the app uses. A test that hardcodes two columns claims
  /// coverage at a width the app renders differently.
  static int recipeGridColumns(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < recipeGridMinTwoColumnWidth) {
      return 1;
    }
    return Breakpoints.valueFor<int>(
      context: context,
      mobile: 2,
      tablet: 3,
      desktop: 4,
    );
  }

  /// The recipe photo's shape on a grid tile.
  ///
  /// A shape rather than a height, because the tile's width is decided by the
  /// column count and the screen. Nothing below the photo is measured against
  /// it — that content sizes to itself and the row sizes to its tallest card —
  /// so this number decides how much picture a grid tile shows and nothing
  /// else (BUT-1911).
  static const double recipeGridImageAspectRatio = 4 / 3;

  /// How tall a card is relative to its width, in the LIST toggle's grid.
  ///
  /// One caller: `SliverResponsiveListGrid` on Mina recept, which
  /// lays out DETAILED cards in a grid on tablet and desktop and a plain list
  /// on a phone. The grid toggle no longer reads it — that layout sizes each
  /// row to its tallest card and needs no ratio at all (BUT-1911).
  ///
  /// The growth factor came from measuring the GRID card, which is a different
  /// card in a different layout. Whether it is right for a detailed card on a
  /// tablet has not been measured, and no test pins it. Named rather than
  /// tuned blind: BUT-1911 scoped it out deliberately.
  ///
  /// What the factor does: a constant ratio cannot hold text that scales, so
  /// the box grows with the text scale, clamped at 2x. Past 2x it freezes while
  /// the text keeps growing.
  static double recipeGridAspectRatio(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return gridAspectRatio / (1 + (textScale - 1) * 0.25);
  }

  /// Get responsive card padding
  /// Returns padding for cards:
  /// - Mobile: 16px
  /// - Tablet: 20px
  /// - Desktop: 24px
  static EdgeInsets responsiveCardPadding(BuildContext context) {
    final padding = Breakpoints.valueFor(
      context: context,
      mobile: spacingMd,
      tablet: spacingLg - spacingXs,
      desktop: spacingLg,
    );
    return EdgeInsets.all(padding);
  }

  /// Get responsive avatar size
  /// Returns avatar size based on screen:
  /// - Mobile: 40px
  /// - Tablet: 48px
  /// - Desktop: 56px
  static double responsiveAvatarSize(BuildContext context) {
    return Breakpoints.valueFor(
      context: context,
      mobile: 40.0,
      tablet: 48.0,
      desktop: 56.0,
    );
  }

  /// Get responsive button height
  /// Returns button height:
  /// - Mobile: 48px (min touch target)
  /// - Tablet: 52px
  /// - Desktop: 56px
  static double responsiveButtonHeight(BuildContext context) {
    return Breakpoints.valueFor(
      context: context,
      mobile: minTouchTarget,
      tablet: 52.0,
      desktop: buttonHeight,
    );
  }

  /// Get responsive image size for thumbnails
  /// Returns thumbnail size:
  /// - Mobile: 80px
  /// - Tablet: 96px
  /// - Desktop: 120px
  static double responsiveThumbnailSize(BuildContext context) {
    return Breakpoints.valueFor(
      context: context,
      mobile: imageSizeThumbnail,
      tablet: 96.0,
      desktop: thumbnailLargeSize,
    );
  }

  /// Get responsive recipe card image height
  /// Returns image height for recipe cards:
  /// - Mobile: 160px
  /// - Tablet: 200px
  /// - Desktop: 240px
  static double responsiveRecipeImageHeight(BuildContext context) {
    return Breakpoints.valueFor(
      context: context,
      mobile: recipeImageHeight,
      tablet: 200.0,
      desktop: 240.0,
    );
  }

  /// Get responsive grid cross-axis count
  /// Returns number of columns for grid:
  /// - Mobile: 1 column
  /// - Tablet: 2 columns
  /// - Desktop: 3 columns
  static int responsiveGridColumns(BuildContext context) {
    return Breakpoints.getGridColumnCount(context);
  }

  /// Get responsive card grid columns
  /// Returns number of columns for card grid (more conservative):
  /// - Mobile: 1 column
  /// - Tablet: 2 columns
  /// - Desktop: 2 columns
  /// - Large Desktop: 3 columns
  static int responsiveCardColumns(BuildContext context) {
    return Breakpoints.getCardColumnCount(context);
  }

  /// Get maximum content width for readability
  /// Prevents content from being too wide on large screens:
  /// - Mobile: No limit
  /// - Tablet: 800px
  /// - Desktop: 1200px
  static double responsiveMaxContentWidth(BuildContext context) {
    return Breakpoints.getMaxContentWidth(context);
  }

  /// Get maximum form width
  /// Forms should be centered and constrained on large screens:
  /// - Mobile: No limit
  /// - Tablet: 600px
  /// - Desktop: 600px
  static double responsiveMaxFormWidth(BuildContext context) {
    return Breakpoints.getMaxFormWidth(context);
  }

  /// Get responsive dialog width
  /// Dialogs should be comfortable to read:
  /// - Mobile: No limit (full width with padding)
  /// - Tablet: 500px
  /// - Desktop: 600px
  static double responsiveDialogWidth(BuildContext context) {
    return Breakpoints.getMaxDialogWidth(context);
  }

  /// Get responsive elevation for cards
  /// Subtle elevation on mobile, more prominent on larger screens:
  /// - Mobile: 2.0
  /// - Tablet: 4.0
  /// - Desktop: 4.0
  static double responsiveCardElevation(BuildContext context) {
    return Breakpoints.valueFor(
      context: context,
      mobile: elevationLow,
      tablet: elevationMedium,
      desktop: elevationMedium,
    );
  }

  /// Get sidebar/navigation rail width
  /// Returns:
  /// - Mobile: 0 (no sidebar, uses bottom nav)
  /// - Tablet: 72 (NavigationRail compact)
  /// - Desktop: 256 (Drawer expanded)
  static double responsiveSidebarWidth(BuildContext context) {
    return Breakpoints.valueFor(
      context: context,
      mobile: 0,
      tablet: 72,
      desktop: 256,
    );
  }

  // ── Role-named sizes (values are fixed layout measures, not scale steps) ──

  /// Small filled dot marking status: unread, priority, shopper, live pulse.
  static const double statusDotSize = 8.0;

  /// The leading marker disc on a home-screen row.
  static const double hemMarkerDiscSize = 7.0;

  /// The pulsing dot on a running cooking session.
  static const double pulseDotSize = 10.0;

  /// The online indicator on a conversation avatar.
  static const double onlineStatusDotSize = 10.0;

  /// One dot of the typing indicator.
  static const double typingDotSize = 4.0;

  /// The bullet disc in an onboarding list row.
  static const double onboardingBulletSize = 14.0;

  /// Avatar in a rating breakdown row.
  static const double ratingRowAvatarSize = 34.0;

  /// Avatar in the rating entry header.
  static const double ratingEntryAvatarSize = 64.0;

  /// Avatar in compact member rows (who-is-eating, eater chips).
  static const double familyAvatarCompactSize = 28.0;

  /// Avatar disc in chat system messages and the typing indicator.
  static const double messagingAvatarSize = 32.0;

  /// The vegetable illustration in the seasonal hero header.
  static const double seasonalIllustrationSize = 28.0;

  /// The cloche on the start splash.
  static const double splashClocheSize = 150.0;

  /// The state circle over a photo while uploading.
  static const double uploadStateCircleSize = 60.0;

  /// The numbered step disc in import progress.
  static const double importStepDiscSize = 28.0;

  /// The select/deselect circle on an import text line.
  static const double selectionIndicatorSize = 24.0;

  // ── Role-named constraints ───────────────────────────────────────────────

  /// Minimum height of a sheet row.
  static const double sheetRowMinHeight = 56.0;

  /// Minimum height of a tall row (pantry sheet, empty-state action).
  static const double tallRowMinHeight = 64.0;

  /// Maximum height of the heirloom section on the tablet recipe layout.
  static const double heirloomTabletMaxHeight = 420.0;

  /// Maximum height of the draft list in the draft recovery dialog.
  static const double draftListMaxHeight = 300.0;

  /// Minimum width of the draft list in the draft recovery dialog.
  static const double draftDialogMinWidth = 280.0;

  /// Maximum height of the list in the add-recipe-to-list dialog.
  static const double addToListMaxHeight = 220.0;

  /// Maximum height of the ingredient suggestion list.
  static const double suggestionListMaxHeight = 180.0;

  /// Minimum height of the share dialog's target area.
  static const double shareTargetsMinHeight = 100.0;

  /// Maximum height of the share dialog's target area.
  static const double shareTargetsMaxHeight = 300.0;

  /// Minimum width of the leading gutter in the week list.
  static const double weekListGutterMinWidth = 40.0;

  /// Maximum height of an image in a chat bubble.
  static const double chatImageMaxHeight = 300.0;

  /// Maximum height of the pending invitees list.
  static const double pendingInviteesMaxHeight = 132.0;

  /// Maximum height of the friend picker in the create-group dialog.
  static const double friendPickerMaxHeight = 200.0;

  // ── Role-named gaps and column widths ────────────────────────────────────

  /// Gap between the sync icon and its text in the more-view sync band.
  static const double syncBandIconGap = 10.0;

  /// Width of the day-name column in the calendar at text scale 1.
  static const double dayColumnBaseWidth = 48.0;

  /// Width of the field-name column in a diff row.
  static const double diffFieldNameWidth = 72.0;

  /// Width of the name column in the presence overview.
  static const double presenceNameColumnWidth = 92.0;

  /// Corner radius of the short accent bar in a page rule.
  static const double ruleAccentRadius = 2.0;

  /// Gap between a calendar marker's icon and its count.
  static const double markerCountGap = 2.0;
}
