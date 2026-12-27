/// "Maten ska vara": the app's own allergen and diet keys as chips. No free
/// text and no names.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/week_parties.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';

/// The chips shown before "Visa fler".
const List<String> kFirstPartyNeeds = [
  'nötter',
  'laktos',
  'gluten',
  'vegetarisk',
];

/// What is chosen when the sheet closes, however it is closed.
Future<Set<String>> showPartyNeedsSheet(
  BuildContext context, {
  required String dayName,
  required Set<String> chosen,
}) async {
  final picked = {...chosen};
  await showButlerySheet<void>(
    context: context,
    builder: (_) => _NeedsSheet(dayName: dayName, chosen: picked),
  );
  return picked;
}

class _NeedsSheet extends StatefulWidget {
  const _NeedsSheet({required this.dayName, required this.chosen});

  final String dayName;

  /// Changed in place.
  final Set<String> chosen;

  @override
  State<_NeedsSheet> createState() => _NeedsSheetState();
}

class _NeedsSheetState extends State<_NeedsSheet> {
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final keys = [
      ...kFirstPartyNeeds,
      for (final key in PartyNeeds.keys)
        if (!kFirstPartyNeeds.contains(key) &&
            (_more || widget.chosen.contains(key)))
          key,
    ];
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(
              title: l10n.partyNeedsRow,
              subtitle: l10n.partyNeedsIntro(widget.dayName),
            ),
            Padding(
              padding: const EdgeInsets.all(AppDimensions.layoutMargin),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: AppDimensions.space8,
                    runSpacing: AppDimensions.space4,
                    children: [
                      for (final key in keys)
                        ButleryFilterChip(
                          key: ValueKey('party-need-$key'),
                          label: needLabel(l10n, key),
                          selected: widget.chosen.contains(key),
                          onSelected: (on) => setState(
                            () => on
                                ? widget.chosen.add(key)
                                : widget.chosen.remove(key),
                          ),
                        ),
                    ],
                  ),
                  if (!_more)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ButleryTextButton(
                        label: l10n.partyNeedsShowMore,
                        flushStart: true,
                        onPressed: () => setState(() => _more = true),
                      ),
                    ),
                  const SizedBox(height: AppDimensions.space12),
                  ActionButtons.primaryButton(
                    context,
                    label: l10n.commonDone,
                    isExpanded: true,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
