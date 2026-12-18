import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;

/// Digits only, shown with thousands separators: "95000" reads as "95,000".
///
/// A price of 950000 and one of 95000 look alike at a glance when they are a
/// bare run of zeros, and the review step is too late to notice the extra
/// one. The value handed on still has to have its commas stripped — the
/// listing controller does that in `setPrice` and `setKm`.
class ThousandsInputFormatter extends TextInputFormatter {
  const ThousandsInputFormatter();

  static final _fmt = NumberFormat('#,###', 'en');

  /// "95000" → "95,000"; anything without a digit → "".
  static String format(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    return _fmt.format(int.parse(digits));
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    // Leading zeros and absurd lengths are cut rather than formatted.
    final trimmed = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final capped = trimmed.length > 9 ? trimmed.substring(0, 9) : trimmed;
    final text = format(capped);

    // Keep the caret after the same number of digits it was after, so
    // typing in the middle does not throw it to the end.
    final cursor = newValue.selection.baseOffset.clamp(0, newValue.text.length);
    final digitsBefore = newValue.text
        .substring(0, cursor)
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length;
    var seen = 0;
    var offset = 0;
    while (offset < text.length && seen < digitsBefore) {
      if (text.codeUnitAt(offset) != 0x2C) seen++;
      offset++;
    }
    if (digitsBefore == 0) offset = 0;
    if (digitsBefore >= capped.length) offset = text.length;

    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
