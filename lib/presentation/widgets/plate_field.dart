import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/utils/plate_formatter.dart';

/// The number field, drawn as an Israeli number plate.
///
/// **The plate is the one object every buyer already has in front of them.**
/// It is on the car in the car park and in the photo of somebody else's
/// advert, so the field looks like the thing being copied from: yellow, black
/// digits, the blue band on the left. Typing into it groups the digits the way
/// the plate prints them (`12-345-67`, then `123-45-678` once an eighth digit
/// arrives — see [PlateFormatter.asTyped]).
///
/// The colours are the plate's own and identical in both themes; see
/// `AppPalette.plateYellow`.
///
/// The field holds the dashed text. Callers take
/// `PlateFormatter.digitsOnly(controller.text)` before validating or asking
/// the registry.
class PlateField extends StatelessWidget {
  const PlateField({
    super.key,
    required this.controller,
    this.onSubmitted,
    this.autofocus = false,
    this.errorText,
  });

  final TextEditingController controller;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  /// Shown under the plate, in the error colour, when set.
  final String? errorText;

  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hasError = errorText != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'מספר רישוי',
          textField: true,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: c.plateYellow,
              borderRadius: BorderRadius.circular(AppRadius.xs),
              border: Border.all(
                color: hasError ? c.errorRed : c.plateInk,
                width: hasError ? 3 : 2.5,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            // A plate reads left to right whatever the language around it:
            // the band is on the left and the digits run LTR.
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 34,
                    color: c.plateBand,
                    alignment: Alignment.bottomCenter,
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'IL',
                      style: TextStyle(
                        color: c.onBrand,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: TextField(
                        controller: controller,
                        autofocus: autofocus,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.search,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.ltr,
                        inputFormatters: const [PlateInputFormatter()],
                        cursorColor: c.plateInk,
                        style: TextStyle(
                          color: c.plateInk,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                          height: 1.1,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        decoration: InputDecoration(
                          isCollapsed: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintText: '12-345-67',
                          hintStyle: TextStyle(
                            color: c.plateInk.withValues(alpha: 0.28),
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                          ),
                        ),
                        onSubmitted: onSubmitted,
                      ),
                    ),
                  ),
                  // Balances the band, so the digits sit in the middle of the
                  // plate and not of what is left beside the band.
                  const SizedBox(width: 22),
                ],
              ),
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: AppSpace.xs),
          Text(
            errorText!,
            style: TextStyle(color: c.errorRed, fontSize: 12.5),
          ),
        ],
      ],
    );
  }
}

/// Keeps a plate to digits, at most eight, grouped as it is typed.
///
/// The cursor always lands at the end: a plate is read off a car and typed in
/// order, and re-grouping on the eighth digit moves every dash anyway.
class PlateInputFormatter extends TextInputFormatter {
  const PlateInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = PlateFormatter.digitsOnly(newValue.text);
    // Deleting a dash deletes the digit before it — otherwise backspace would
    // remove the dash, the formatter would put it straight back, and the key
    // would seem to do nothing.
    if (newValue.text.length < oldValue.text.length &&
        digits == PlateFormatter.digitsOnly(oldValue.text) &&
        digits.isNotEmpty) {
      digits = digits.substring(0, digits.length - 1);
    }
    final text = PlateFormatter.asTyped(digits);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
