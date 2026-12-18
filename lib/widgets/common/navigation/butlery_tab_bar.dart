// lib/widgets/common/navigation/butlery_tab_bar.dart
//
// The page-level tab bar: the one place a raw TabBar is built. The light tone
// is what the theme draws; the ink tone is for a bar sitting on the dark
// ink surface (the admin top bar).
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';

enum ButleryTabBarTone { light, ink }

class ButleryTabBar extends StatelessWidget {
  const ButleryTabBar({
    required this.tabs,
    this.controller,
    this.tone = ButleryTabBarTone.light,
    this.scrollable = false,
    this.startAligned = false,
    super.key,
  });

  /// [Tab] or [ButleryTab] items.
  final List<Widget> tabs;

  /// Falls back to the enclosing [DefaultTabController].
  final TabController? controller;
  final ButleryTabBarTone tone;

  /// Tabs take their own width and scroll.
  final bool scrollable;

  /// With [scrollable], the tabs start flush at the edge instead of after the
  /// Material leading offset.
  final bool startAligned;

  @override
  Widget build(BuildContext context) {
    final tabAlignment = scrollable && startAligned ? TabAlignment.start : null;
    if (tone == ButleryTabBarTone.light) {
      return TabBar(
        controller: controller,
        isScrollable: scrollable,
        tabAlignment: tabAlignment,
        tabs: tabs,
      );
    }
    final cs = Theme.of(context).colorScheme;
    return Theme(
      data: ButleryControlFocus.themeWithoutFocusTint(Theme.of(context)),
      child: TabBar(
        controller: controller,
        isScrollable: scrollable,
        tabAlignment: tabAlignment,
        dividerColor: Colors.transparent,
        overlayColor: ButleryControlFocus.withoutFocusTint(null),
        labelColor: cs.onPrimary,
        unselectedLabelColor: AppModeColors.textDisabledOnInk(),
        indicatorColor: context.modeColors.accentOnInk,
        indicatorWeight: AppDimensions.borderWidthThick,
        tabs: tabs,
      ),
    );
  }
}
