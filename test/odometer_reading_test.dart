import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/gov_data_model.dart';
import 'package:bonnetcheck/presentation/widgets/gov_data_card_widget.dart';
import 'package:bonnetcheck/presentation/widgets/share_check_result.dart';

/// The official odometer reading, in each of the four answers the registry
/// can give.
///
/// Reported by David on 07/12/2026: a plate check showed no kilometres and
/// said nothing about why. The reading comes from a separate dataset that
/// does not cover every car — in a sample that day, no seven-digit plate had
/// a record at all — and the card simply vanished. It also printed
/// "0 ק"מ" as an official reading for a car that had never been tested,
/// which is what the dataset's zero means.
void main() {
  GovData car({Map<String, dynamic>? history, Set<GovDataset> missing = const {}}) =>
      GovData.fromApi({
        'tozeret_nm': 'מאזדה',
        'kinuy_mishari': 'CX-5',
        'shnat_yitzur': 2019,
        'mispar_rechev': 12345678,
      }).withExtras(history: history, recalls: const [], missing: missing);

  Future<void> show(WidgetTester t, GovData data) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(child: GovDataCard(data: data)),
      ),
    ));
    await t.pump();
  }

  testWidgets('a reading is shown as the number', (t) async {
    await show(t, car(history: {'kilometer_test_aharon': 82705}));
    expect(find.text('82,705 ק"מ'), findsOneWidget);
  });

  testWidgets('zero is "not tested yet", never "0 km"', (t) async {
    await show(t, car(history: {'kilometer_test_aharon': 0}));
    expect(find.text('0 ק"מ'), findsNothing);
    expect(find.textContaining('טרם עבר טסט'), findsOneWidget);
  });

  testWidgets('no record says the public dataset has none', (t) async {
    await show(t, car());
    expect(find.text('מד אוץ רשמי (בטסט האחרון)'), findsOneWidget,
        reason: 'the row stays, so the silence is explained');
    expect(find.textContaining('אין קריאת מד אוץ לרכב הזה'), findsOneWidget);
  });

  testWidgets('a dataset that did not answer is not "no record"', (t) async {
    await show(t, car(missing: {GovDataset.history}));
    expect(find.textContaining('לא הצלחנו לקבל'), findsOneWidget);
    expect(find.textContaining('אין קריאת מד אוץ'), findsNothing);
  });

  test('the shared summary leaves out a zero reading', () {
    final withTest = GovData.fromApi({
      'tozeret_nm': 'מאזדה',
      'mispar_rechev': 12345678,
      'mivchan_acharon_dt': '2026-01-01',
    }).withExtras(history: {'kilometer_test_aharon': 0}, recalls: const []);
    expect(checkShareText(withTest), isNot(contains('0 ק"מ')));
  });
}
