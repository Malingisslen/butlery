import 'package:flutter/material.dart';

import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/menu/party/guest_needs_notice.dart';

/// [GuestNeedsNotice] at the very top of cooking mode (V-257). What the dish
/// contains comes first; at a large text size on a low screen the rest is
/// scrolled to, so the step keeps its room.
class CookingGuestNeeds extends StatefulWidget {
  const CookingGuestNeeds(this.verdict, {super.key});

  final GuestDishVerdict? verdict;

  @override
  State<CookingGuestNeeds> createState() => _CookingGuestNeedsState();
}

class _CookingGuestNeedsState extends State<CookingGuestNeeds> {
  static const _maxShareOfHeight = 0.25;

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.verdict == null) return const SizedBox.shrink();
    final ink = Theme.of(context).colorScheme.onPrimary;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * _maxShareOfHeight,
      ),
      child: RawScrollbar(
        controller: _scroll,
        thumbVisibility: true,
        thumbColor: ink,
        child: SingleChildScrollView(
          controller: _scroll,
          child: GuestNeedsNotice(
            widget.verdict,
            ink: ink,
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space8,
            ),
          ),
        ),
      ),
    );
  }
}
