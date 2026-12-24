import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/theme/app_palette.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/models/gov_data_model.dart';
import 'package:bonnetcheck/presentation/providers/gov_api_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/check_plate_screen.dart';
import 'package:bonnetcheck/presentation/widgets/brand_panel.dart';
import 'package:bonnetcheck/presentation/widgets/car_art.dart';
import 'package:bonnetcheck/presentation/widgets/car_card_widget.dart';
import 'package:bonnetcheck/presentation/widgets/primary_button_widget.dart';

/// The deep green panel and the drawn car, the two pieces the 0.9.61 look is
/// built on.
void main() {
  double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  Widget host(Widget child, {ThemeData? theme}) => MaterialApp(
        theme: theme ?? AppTheme.light,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: child),
        ),
      );

  for (final (name, p) in [
    ('light', AppPalette.light),
    ('dark', AppPalette.dark),
  ]) {
    test('$name: every ink reads at both ends of the gradient', () {
      final inks = BrandPanel.inksOn(p);
      for (final end in [p.tealFill, p.brandDeep]) {
        for (final (ink, c) in [
          ('primary', inks.textPrimary),
          ('muted', inks.textMuted),
          ('subtle', inks.textSubtle),
          ('green', inks.tealText2),
          ('error', inks.errorRed),
        ]) {
          expect(contrast(c, end), greaterThan(4.5), reason: '$ink on $end');
        }
      }
    });

    testWidgets('$name: a button inside is white, with a heavy label',
        (t) async {
      await t.pumpWidget(host(
        BrandPanel(child: PrimaryButton(label: 'בדקו', onPressed: () {})),
        theme: name == 'light' ? AppTheme.light : AppTheme.dark,
      ));
      await t.pump(const Duration(milliseconds: 400));
      final material = t.widget<Material>(find
          .descendant(
              of: find.byType(ElevatedButton), matching: find.byType(Material))
          .first);
      expect(material.color, p.onBrand);
      final label =
          t.widget<RichText>(find.descendant(
              of: find.text('בדקו'), matching: find.byType(RichText)));
      expect(label.text.style!.color, p.tealFill);
      // It once came out regular: styleFrom's null text style beat the theme's.
      expect(label.text.style!.fontWeight, FontWeight.w800);
    });
  }

  testWidgets('the plate check never shows two green panels', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        govDataForPlateProvider.overrideWith((ref, plate) async =>
            GovData.fromApi({
              'tozeret_nm': 'מאזדה',
              'kinuy_mishari': 'CX-5',
              'mispar_rechev': 12345678,
            })),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Directionality(
            textDirection: TextDirection.rtl, child: CheckPlateScreen()),
      ),
    ));
    expect(find.byType(BrandPanel), findsOneWidget);

    await t.enterText(find.byType(TextField), '12345678');
    await t.tap(find.text('בדקו'));
    await t.pumpAndSettle();
    expect(find.byType(BrandPanel), findsOneWidget);
    // The field is rebuilt when its panel changes. It must keep the number and
    // must not take the focus back, or the keyboard covers the answer.
    expect(find.text('123-45-678'), findsOneWidget);
    expect(t.testTextInput.isVisible, isFalse);
  });

  testWidgets('a listing with no photo shows the drawn car, at any size',
      (t) async {
    final car = CarModel(
      id: 'c',
      plate: '',
      make: 'מאזדה',
      model: 'CX-5',
      year: 2019,
      price: 98000,
      km: 92000,
      hand: 2,
      area: 'חיפה',
      sellerId: 's',
      status: CarStatus.active,
      photos: const [],
      reasonForSelling: '',
      createdAt: DateTime(2026, 12, 1),
    );
    await t.pumpWidget(
        host(ListView(children: [CarCard(car: car, onTap: () {})])));
    expect(find.byType(CarArt), findsOneWidget);

    for (final size in const [Size(60, 68), Size(88, 88), Size(390, 260)]) {
      await t.pumpWidget(host(Center(
          child: SizedBox.fromSize(size: size, child: const CarPlaceholder()))));
      expect(t.takeException(), isNull, reason: '$size');
      final art = t.getRect(find.byType(CarArt));
      final box = t.getRect(find.byType(CarPlaceholder));
      expect(art.width, lessThanOrEqualTo(box.width), reason: '$size');
    }
  });
}
