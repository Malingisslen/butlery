import 'dart:async';

import 'package:butlery/views/sync/sync_queue_view.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/sync/sync_queue_indicator.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/menu/menu_state_manager.dart'
    show SavedMenuInfo;

// Import all split modules
import 'package:butlery/widgets/common/layout/status_indicators.dart';
import 'package:butlery/widgets/common/menu_persistence/menu_save_dialog.dart';
import 'package:butlery/widgets/common/menu_persistence/menu_load_dialog.dart';

// Import responsive infrastructure
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/core/responsive/responsive_builder.dart';
import 'package:butlery/widgets/common/responsive/responsive_grid.dart';

/// Facade for layout components. Delegates to specialized layout modules.
class LayoutComponents {
  /// Offline banner; [pendingCount] and [onTap] as on OfflineIndicator.
  ///
  /// P4-U19: "Offline är en banner … och den är en kontroll: den leder till
  /// kövyn". Without [onTap] the banner opens
  /// "Väntar på synk", and without [pendingCount] it reads the queue's live
  /// count, the same number the queue view shows.
  static Widget offlineIndicator({int? pendingCount, VoidCallback? onTap}) {
    return QueueCountsBuilder(
      builder: (context, counts) => StatusIndicators.offlineIndicator(
        pendingCount: pendingCount ?? counts.waiting,
        onTap: onTap ?? () => unawaited(showSyncQueueSheet(context)),
      ),
    );
  }

  /// Small offline status icon for app bar
  static Widget offlineStatusIcon() {
    return StatusIndicators.offlineStatusIcon();
  }

  /// Dialog for saving a menu with name, comment and social sharing.
  static Future<void> showSaveMenuDialog(
    BuildContext context, {
    required MenuViewModel viewModel,
    List<dynamic>? availableFriends,
    List<WeekTemplateEntry> weekEntries = const [],
  }) {
    return showButleryDialog<void>(
      context: context,
      builder: (context) => SaveMenuDialog(
        viewModel: viewModel,
        availableFriends: availableFriends,
        weekEntries: weekEntries,
      ),
    );
  }

  /// Bottom sheet for loading a saved menu or template.
  static Future<void> showLoadMenuDialog(
    BuildContext context, {
    required MenuViewModel viewModel,
    ValueChanged<String>? onTemplateSelected,
    ValueChanged<SavedMenuInfo>? onUseWeekTemplate,
    Future<bool> Function(String menuId, String name)? onRenameWeekTemplate,
    ValueChanged<WeeklyMenuPlan>? onUseOwnWeek,
  }) {
    return showButlerySheet<void>(
      context: context,
      builder: (context) => LoadMenuBottomSheet(
        viewModel: viewModel,
        onTemplateSelected: onTemplateSelected,
        onUseWeekTemplate: onUseWeekTemplate,
        onRenameWeekTemplate: onRenameWeekTemplate,
        onUseOwnWeek: onUseOwnWeek,
      ),
    );
  }

  /// Responsive builder that switches layouts based on screen size
  /// **Usage Example:**
  /// ```dart
  /// LayoutComponents.responsiveBuilder(
  ///   mobile: (context) => MobileLayout(),
  ///   tablet: (context) => TabletLayout(),
  ///   desktop: (context) => DesktopLayout(),
  /// );
  /// ```
  static Widget responsiveBuilder({
    required ResponsiveWidgetBuilder mobile,
    ResponsiveWidgetBuilder? tablet,
    ResponsiveWidgetBuilder? desktop,
  }) {
    return ResponsiveBuilder(
      mobile: mobile,
      tablet: tablet,
      desktop: desktop,
    );
  }

  /// Responsive grid with auto-adjusting column count
  /// **Column counts:**
  /// - Mobile: 1 column
  /// - Tablet: 2 columns
  /// - Desktop: 3 columns
  /// - Large Desktop: 4 columns
  /// **Usage Example:**
  /// ```dart
  /// LayoutComponents.responsiveGrid(
  ///   children: recipeCards,
  ///   mobileColumns: 1,
  ///   tabletColumns: 2,
  ///   desktopColumns: 3,
  /// );
  /// ```
  static Widget responsiveGrid({
    required List<Widget> children,
    double? spacing,
    int? mobileColumns,
    int? tabletColumns,
    int? desktopColumns,
    double? childAspectRatio,
    double? mainAxisSpacing,
    double? crossAxisSpacing,
    EdgeInsetsGeometry? padding,
    bool shrinkWrap = false,
    ScrollPhysics? physics,
  }) {
    return ResponsiveGrid(
      spacing: spacing,
      mobileColumns: mobileColumns,
      tabletColumns: tabletColumns,
      desktopColumns: desktopColumns,
      childAspectRatio: childAspectRatio,
      mainAxisSpacing: mainAxisSpacing,
      crossAxisSpacing: crossAxisSpacing,
      padding: padding,
      shrinkWrap: shrinkWrap,
      physics: physics,
      children: children,
    );
  }

  /// Check if current screen is mobile (< 600px)
  static bool isMobile(BuildContext context) => Breakpoints.isMobile(context);

  /// Check if current screen is tablet (600-1024px)
  static bool isTablet(BuildContext context) => Breakpoints.isTablet(context);

  /// Check if current screen is desktop (>= 1024px)
  static bool isDesktop(BuildContext context) => Breakpoints.isDesktop(context);

  /// Get responsive value based on screen size
  /// **Usage Example:**
  /// ```dart
  /// final columns = LayoutComponents.valueFor(
  ///   context: context,
  ///   mobile: 1,
  ///   tablet: 2,
  ///   desktop: 3,
  /// );
  /// ```
  static T valueFor<T>({
    required BuildContext context,
    required T mobile,
    T? tablet,
    T? desktop,
  }) {
    return Breakpoints.valueFor(
      context: context,
      mobile: mobile,
      tablet: tablet,
      desktop: desktop,
    );
  }
}
