/// The reminder at the very top of cooking mode (BUT-2488 del 5).
library;

import 'package:flutter/material.dart';

import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/menu/adapt/portion_apart_note.dart';

class CookingPortionApart extends StatelessWidget {
  const CookingPortionApart(this.swaps, {super.key});

  final List<ShownSwap> swaps;

  @override
  Widget build(BuildContext context) {
    if (!swaps.any((s) => s.onPortion)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      child: PortionApartNote(
        swaps,
        color: Theme.of(context).colorScheme.onPrimary,
      ),
    );
  }
}
