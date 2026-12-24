/// FAQ view displaying common questions and answers for Butlery users.

import 'package:butlery/services/search/typo_search.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/icons/butlery_expansion_chevron.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';

/// Simple FAQ page with Swedish Q&A content in expandable tiles. The first
/// answer stands open, as the sketch draws it.
class FaqView extends StatefulWidget {
  const FaqView({super.key});

  @override
  State<FaqView> createState() => _FaqViewState();
}

class _FaqViewState extends State<FaqView> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final all = [
      (l10n.faqQ1, l10n.faqA1),
      (l10n.faqQ2, l10n.faqA2),
      (l10n.faqQ3, l10n.faqA3),
      (l10n.faqQ4, l10n.faqA4),
      (l10n.faqQ5, l10n.faqA5),
    ];
    final words = _query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final searching = words.isNotEmpty;
    // Question and answer both count, so a word from the answer finds it.
    final questions = TypoSearch.filter(
      all,
      _query,
      exact: (qa) => words.every('${qa.$1} ${qa.$2}'.toLowerCase().contains),
      texts: (qa) => [qa.$1, qa.$2],
    );
    final margin = ButleryPageBody.margin(
      context,
      bottom: AppDimensions.space24,
    );
    return ButleryPage.undersida(
      title: l10n.profileFaq,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: margin.copyWith(bottom: AppDimensions.space8),
            child: ButlerySearchBox(
              hintText: l10n.faqSearchHint,
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          Expanded(
            child: ListView(
              padding: margin.copyWith(top: 0),
              children: [
                if (questions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDimensions.space16,
                    ),
                    child: Text(
                      l10n.faqSearchNoResults,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (var i = 0; i < questions.length; i++)
                  _FaqTile(
                    // Keyed on the question so a tile keeps its open state as
                    // the list narrows, and on searching so the first-open
                    // default is re-applied when the search starts or ends.
                    key: ValueKey('faq-${questions[i].$1}-$searching'),
                    question: questions[i].$1,
                    answer: questions[i].$2,
                    initiallyExpanded: searching
                        ? questions.length == 1
                        : i == 0,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Single expandable FAQ tile.
class _FaqTile extends StatelessWidget {
  final String question;
  final String answer;
  final bool initiallyExpanded;

  const _FaqTile({
    super.key,
    required this.question,
    required this.answer,
    required this.initiallyExpanded,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // A plain row on the paper: the theme's list tiles are filled, and the
    // question is one of those inside.
    return ListTileTheme.merge(
      tileColor: Colors.transparent,
      child: _tile(cs),
    );
  }

  Widget _tile(ColorScheme cs) {
    return ExpansionTile(
      initiallyExpanded: initiallyExpanded,
      backgroundColor: Colors.transparent,
      collapsedBackgroundColor: Colors.transparent,
      trailing: const ButleryExpansionChevron(),
      title: Text(
        question,
        style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
      ),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(
        bottom: AppDimensions.space16,
      ),
      shape: Border(
        bottom: BorderSide(
          color: cs.outlineVariant,
          width: AppDimensions.borderWidthStandard,
        ),
      ),
      collapsedShape: Border(
        bottom: BorderSide(
          color: cs.outlineVariant,
          width: AppDimensions.borderWidthStandard,
        ),
      ),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            answer,
            style: AppTextStyles.bodyMedium.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
