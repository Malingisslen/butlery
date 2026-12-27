import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/layout/word_fit.dart';

/// Whether the screen itself is low, a phone in landscape. It never depends on
/// the keyboard: a dialog that changed shape as the keyboard opened would
/// rebuild the field being typed in.
bool isPickerScreenLow(BuildContext context) =>
    MediaQuery.sizeOf(context).height < 480;

/// The body of a recipe picking dialog: search and counts over the list.
///
/// Where they would leave the list no height, at large text or with a keyboard
/// up, they scroll away with it.
class RecipePickerBody extends StatefulWidget {
  const RecipePickerBody({required this.header, required this.list, super.key});

  final List<Widget> header;
  final Widget list;

  @override
  State<RecipePickerBody> createState() => _RecipePickerBodyState();
}

class _RecipePickerBodyState extends State<RecipePickerBody> {
  /// Under this the search and counts take most of the body.
  static const double _lowBody = 260;

  // Moves the search field, with its focus, between the two layouts.
  final _header = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final header = Column(
          key: _header,
          mainAxisSize: MainAxisSize.min,
          children: widget.header,
        );
        if (!isLargeText(context) && constraints.maxHeight >= _lowBody) {
          return Column(
            children: [
              header,
              Expanded(child: widget.list),
            ],
          );
        }
        return NestedScrollView(
          headerSliverBuilder: (_, _) => [SliverToBoxAdapter(child: header)],
          body: widget.list,
        );
      },
    );
  }
}
