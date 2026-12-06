import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/core/theme/app_palette.dart';
import 'package:bonnetcheck/core/utils/plate_formatter.dart';
import 'package:bonnetcheck/data/models/gov_data_model.dart';
import 'package:bonnetcheck/presentation/providers/gov_api_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/check_plate_screen.dart';
import 'package:bonnetcheck/presentation/widgets/plate_field.dart';

/// The plate field: an Israeli number plate the reader types into.
///
/// Since 12/2026 it is the first thing on Home, so the way it groups digits is
/// the first thing anyone sees the app do.
void main() {
  group('grouping, as printed on the plate', () {
    test('seven digits are 2-3-2, eight are 3-2-3', () {
      // Swapped until 12/2026 — every plate the app printed was grouped the
      // way no real plate is.
      expect(PlateFormatter.withDashes('1234567'), '12-345-67');
      expect(PlateFormatter.withDashes('12345678'), '123-45-678');
    });

    test('as it is typed, re-grouping when the eighth digit arrives', () {
      expect(PlateFormatter.asTyped('1'), '1');
      expect(PlateFormatter.asTyped('12'), '12');
      expect(PlateFormatter.asTyped('123'), '12-3');
      expect(PlateFormatter.asTyped('123456'), '12-345-6');
      expect(PlateFormatter.asTyped('1234567'), '12-345-67');
      expect(PlateFormatter.asTyped('12345678'), '123-45-678');
    });

    test('never more than eight digits, and nothing but digits', () {
      expect(PlateFormatter.asTyped('123456789'), '123-45-678');
      expect(PlateFormatter.asTyped('12a-34'), '12-34');
    });
  });

  group('the input formatter', () {
    const f = PlateInputFormatter();
    TextEditingValue v(String t) => TextEditingValue(
        text: t, selection: TextSelection.collapsed(offset: t.length));

    test('a pasted plate with any separators comes out grouped', () {
      expect(f.formatEditUpdate(v(''), v('12 345 678')).text, '123-45-678');
    });

    test('backspace over a dash removes the digit before it', () {
      // Otherwise the formatter puts the dash straight back and the key seems
      // to do nothing.
      expect(f.formatEditUpdate(v('12-3'), v('123')).text, '12');
      expect(f.formatEditUpdate(v('12-345-6'), v('12-3456')).text, '12-345');
    });

    test('the cursor stays at the end', () {
      final out = f.formatEditUpdate(v('12-345-6'), v('12-345-67'));
      expect(out.selection.baseOffset, out.text.length);
    });
  });

  test('the plate looks the same in both themes', () {
    // A picture of a physical object, like a photo.
    expect(AppPalette.dark.plateYellow, AppPalette.light.plateYellow);
    expect(AppPalette.dark.plateInk, AppPalette.light.plateInk);
    expect(AppPalette.dark.plateBand, AppPalette.light.plateBand);
  });

  testWidgets('a plate handed over from Home is checked without a second tap',
      (tester) async {
    final asked = <String>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        govDataForPlateProvider.overrideWith((ref, plate) async {
          asked.add(plate);
          return GovData.fromApi({
            'tozeret_nm': 'מאזדה',
            'kinuy_mishari': 'CX-5',
            'shnat_yitzur': 2017,
            'mispar_rechev': 12345678,
          });
        }),
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: const [AppPalette.light]),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: CheckPlateScreen(initialPlate: '12345678', autoCheck: true),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(asked, ['12345678'], reason: 'digits only, asked once');
    expect(find.text('123-45-678'), findsOneWidget, reason: 'shown grouped');
    expect(find.textContaining('מאזדה'), findsWidgets);
  });
}
