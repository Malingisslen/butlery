import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keeps a field within [maxUnits] as the server counts it: UTF-16 units, so
/// one emoji is two or more. Cuts between whole characters.
/// [LengthLimitingTextInputFormatter] counts characters instead.
class Utf16LengthLimiter extends TextInputFormatter {
  const Utf16LengthLimiter(this.maxUnits);

  final int maxUnits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length <= maxUnits) return newValue;
    final kept = StringBuffer();
    for (final character in newValue.text.characters) {
      if (kept.length + character.length > maxUnits) break;
      kept.write(character);
    }
    final text = kept.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: newValue.selection.end.clamp(0, text.length),
      ),
    );
  }
}
