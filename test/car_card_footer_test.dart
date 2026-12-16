import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/models/model_spec.dart';
import 'package:bonnetcheck/presentation/widgets/car_card_widget.dart';

/// The 12/2026 card pass: the footer line, the price drop's new home, and the
/// chip row that no longer cuts its last chip in half.
void main() {
  // The test font draws every glyph as a full square, far wider than Hebrew
  // in Heebo — a "does this fit" question asked in it answers for a font no
  // reader has. Load the one the app ships.
  setUpAll(() async {
    final loader = FontLoader('Heebo');
    for (final w in ['Regular', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Heebo-$w.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  });

  CarModel car({int reviews = 0, DateTime? created}) => CarModel(
        id: 'c1',
        plate: '88888888',
        make: 'טויוטה',
        model: 'קורולה',
        year: 2021,
        price: 98000,
        km: 41000,
        hand: 1,
        handStated: true,
        area: 'חיפה',
        sellerId: 's1',
        status: CarStatus.active,
        photos: const [],
        reasonForSelling: '',
        createdAt: created ?? DateTime.now(),
        reviewCount: reviews,
        ownership: 'פרטי',
        spec: const ModelSpec(seats: 5, automatic: true),
      );

  Widget host(CarModel c,
      {double? drop, double width = 390, double scale = 1}) {
    return MaterialApp(
      theme: AppTheme.light,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: Builder(
                  builder: (context) => SizedBox(
                    height: CarCard.heightFor(context),
                    child: CarCard(
                      car: c,
                      onTap: () {},
                      onToggleSave: () {},
                      saved: true,
                      priceDrop: drop,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('how long the listing has been up', () {
    final now = DateTime(2026, 12, 16, 9);
    for (final (created, label) in [
      (DateTime(2026, 12, 16, 1), 'פורסם היום'),
      (DateTime(2026, 12, 15, 23), 'פורסם אתמול'),
      (DateTime(2026, 12, 13), 'פורסם לפני 3 ימים'),
      (DateTime(2026, 12, 8), 'פורסם לפני שבוע'),
      (DateTime(2026, 11, 25), 'פורסם לפני 3 שבועות'),
      (DateTime(2026, 9, 1), 'פורסם לפני יותר מחודשיים'),
      // A clock running behind the server must not produce "לפני -1 ימים".
      (DateTime(2026, 12, 17), 'פורסם היום'),
    ]) {
      test('$created → $label', () {
        expect(CarCard.postedLabel(created, now), label);
      });
    }
  });

  testWidgets('a saved car with a price drop AND reviews shows both, apart',
      (t) async {
    // The bug: both pills were pinned to the photo's bottom-end corner, so
    // one was drawn on top of the other and neither could be read.
    await t.pumpWidget(host(car(reviews: 3), drop: 4000));
    expect(t.takeException(), isNull);

    final drop = t.getRect(find.text('ירד ב-4,000 ₪'));
    final reviews = t.getRect(find.text('3 חוות דעת'));
    expect(drop.overlaps(reviews), isFalse,
        reason: 'drop $drop overlaps reviews $reviews');
  });

  testWidgets('the footer shows the drop instead of the age, not beside it',
      (t) async {
    await t.pumpWidget(host(car(), drop: 4000));
    expect(find.text('ירד ב-4,000 ₪'), findsOneWidget);
    expect(find.textContaining('פורסם'), findsNothing);

    await t.pumpWidget(host(car()));
    expect(find.text('פורסם היום'), findsOneWidget);
    expect(find.textContaining('ירד'), findsNothing);
  });

  testWidgets('a zero or negative "drop" is not announced', (t) async {
    await t.pumpWidget(host(car(), drop: 0));
    expect(find.textContaining('ירד'), findsNothing);
  });

  testWidgets('no chip on a phone-width card is cut short', (t) async {
    // Four chips at 390px cut the last one to "בעלות פר…". Seats left the
    // card for that; this keeps a fourth chip from creeping back in.
    await t.pumpWidget(host(car()));
    expect(find.textContaining('מושבים'), findsNothing);
    for (final label in ['41,000 ק"מ', 'אוטומטי', 'בעלות פרטית']) {
      final p = t.renderObject<RenderParagraph>(find.text(label));
      expect(p.didExceedMaxLines, isFalse, reason: '$label was ellipsised');
    }
  });

  testWidgets('the footer fits a narrow card at large text with a drop',
      (t) async {
    for (final scale in [1.0, 1.3, 1.6]) {
      await t.pumpWidget(host(car(reviews: 12), drop: 125000, width: 320,
          scale: scale));
      expect(t.takeException(), isNull, reason: 'text scale $scale');
    }
  });
}
