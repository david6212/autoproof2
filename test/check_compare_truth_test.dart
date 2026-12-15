import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/utils/car_compare.dart';
import 'package:bonnetcheck/core/utils/date_formatter.dart';
import 'package:bonnetcheck/data/models/gov_data_model.dart';
import 'package:bonnetcheck/data/sources/remote/gov_api_service.dart';
import 'package:bonnetcheck/presentation/providers/compare_provider.dart';
import 'package:bonnetcheck/presentation/providers/gov_api_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/check_plate_screen.dart';
import 'package:bonnetcheck/presentation/screens/buyer/compare_screen.dart';
import 'package:bonnetcheck/presentation/widgets/gov_data_card_widget.dart';

import 'car_compare_test.dart' show car;

/// Redesign pass 10. What the two screens say has to match what was asked and
/// what was answered — these are the places it did not.
void main() {
  GovData gov({
    DateTime? expiry,
    String ownership = 'פרטי',
    Set<GovDataset> missing = const {},
  }) {
    final base = GovData.fromApi({
      'tozeret_nm': 'מאזדה',
      'kinuy_mishari': 'CX-5',
      'shnat_yitzur': 2019,
      'tzeva_rechev': 'לבן',
      'sug_delek_nm': 'בנזין',
      'baalut': ownership,
      'mispar_rechev': 12345678,
      if (expiry != null) 'tokef_dt': expiry.toIso8601String().substring(0, 10),
    });
    return base.withExtras(history: null, recalls: const [], missing: missing);
  }

  Future<void> showCard(WidgetTester t, GovData data,
      {ThemeData? theme, double scale = 1, double width = 390}) async {
    t.view.physicalSize = Size(width * 2, 6000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (c, w) => MediaQuery(
          data:
              MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: w!),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
            body: SingleChildScrollView(child: GovDataCard(data: data))),
      ),
    ));
    await t.pumpAndSettle();
  }

  group('days are calendar days', () {
    final noon = DateTime(2026, 3, 10, 12);
    test('today, tomorrow, yesterday', () {
      expect(DateFormatter.daysUntil(DateTime(2026, 3, 10), now: noon), 0);
      expect(DateFormatter.daysUntil(DateTime(2026, 3, 11), now: noon), 1);
      expect(DateFormatter.daysUntil(DateTime(2026, 3, 9), now: noon), -1);
    });
    test('across the clock change', () {
      expect(
          DateFormatter.daysUntil(DateTime(2026, 3, 28),
              now: DateTime(2026, 3, 26, 23, 30)),
          2);
    });
  });

  group('the registry card', () {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    testWidgets('a licence is valid on its last day', (t) async {
      await showCard(t, gov(expiry: today));
      expect(find.textContaining('בתוקף עד היום'), findsOneWidget);
      expect(find.textContaining('הרישיון פג'), findsNothing);
    });

    testWidgets('tomorrow is called tomorrow', (t) async {
      await showCard(
          t, gov(expiry: DateTime(today.year, today.month, today.day + 1)));
      expect(find.textContaining('בתוקף עד מחר'), findsOneWidget);
    });

    testWidgets('a dataset that did not answer is named', (t) async {
      await showCard(t, gov(missing: {GovDataset.recalls}));
      expect(find.text('חלק מהמאגרים לא ענו'), findsOneWidget);
      expect(find.textContaining('ריקול'), findsOneWidget);
      expect(find.textContaining('לא נבדק'), findsOneWidget);
    });

    testWidgets('and nothing is said when they all did', (t) async {
      await showCard(t, gov());
      expect(find.text('חלק מהמאגרים לא ענו'), findsNothing);
    });

    testWidgets('a blank ownership field is not commercial use', (t) async {
      await showCard(t, gov(ownership: ''));
      expect(find.textContaining('שימוש מסחרי'), findsNothing);
      expect(find.textContaining('אינה פרטית'), findsNothing);
    });

    testWidgets('fits a narrow phone at large text, in both themes',
        (t) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await showCard(
            t,
            gov(
                expiry: today,
                ownership: 'השכרה וליסינג',
                missing: GovDataset.values.toSet()),
            theme: theme,
            scale: 1.6,
            width: 320);
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('dark: the year and colour are legible on the header',
        (t) async {
      await showCard(t, gov(), theme: AppTheme.dark);
      final ink = t.widget<Text>(find.text('2019 · לבן')).style!.color!;
      expect(ink.computeLuminance(), greaterThan(0.4));
    });
  });

  group('comparison', () {
    String? cell(List<CompareSection> s, String label) => s
        .expand((x) => x.rows)
        .firstWhere((r) => r.label == label)
        .cells
        .first
        .text;

    test('an unanswered dataset is a dash, never a clean result', () {
      final s = buildComparison([
        car(),
        car(id: 'b')
      ], gov: [
        gov(missing: GovDataset.values.toSet()),
        gov(),
      ]);
      expect(cell(s, 'ריקולים פתוחים'), '—');
      expect(cell(s, 'שינוי מבנה'), '—');
      expect(cell(s, 'ירידה מהכביש'), '—');
    });

    Future<void> open(
        WidgetTester t, Future<GovData?> Function(String) lookup) async {
      t.view.physicalSize = const Size(780, 4000);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          compareSelectionProvider.overrideWith((ref) => CompareSelection()
            ..toggle(car(id: 'a', plate: '11111111'))
            ..toggle(car(id: 'b', plate: '22222222'))),
          govDataForPlateProvider.overrideWith((ref, plate) => lookup(plate)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Directionality(
              textDirection: TextDirection.rtl, child: CompareScreen()),
        ),
      ));
      await t.pump();
      await t.pump();
    }

    testWidgets('an outage is not "no records found", and can be retried',
        (t) async {
      var down = true;
      await open(t, (_) async {
        if (down) throw GovApiException('שגיאת רשת');
        return gov();
      });
      expect(find.textContaining('לא נמצאו רשומות'), findsNothing);
      expect(find.textContaining('לא קיבלנו תשובה מהמרשם'), findsOneWidget);

      down = false;
      await t.tap(find.text('נסו שוב'));
      await t.pump();
      await t.pump();
      expect(find.textContaining('לא קיבלנו תשובה'), findsNothing);
    });

    testWidgets('a lookup still running is not "no records found"', (t) async {
      await open(t, (_) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        return null;
      });
      expect(find.textContaining('לא נמצאו רשומות'), findsNothing);
      expect(find.textContaining('בודקים במרשם'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      await t.pump();
      expect(find.textContaining('לא נמצאו רשומות'), findsOneWidget);
    });

    testWidgets('each car can be removed with a real tap', (t) async {
      await open(t, (_) async => null);
      await t.tap(find.byTooltip('הסירו מההשוואה').first);
      await t.pump();
      expect(find.text('צריך לפחות שני רכבים להשוואה'), findsOneWidget);
    });
  });

  testWidgets('pressing בדקו again after an outage really asks again',
      (t) async {
    var asked = 0;
    await t.pumpWidget(ProviderScope(
      overrides: [
        govDataForPlateProvider.overrideWith((ref, plate) async {
          asked++;
          if (asked == 1) throw GovApiException('שגיאת רשת');
          return gov();
        }),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Directionality(
            textDirection: TextDirection.rtl, child: CheckPlateScreen()),
      ),
    ));
    await t.enterText(find.byType(TextField), '12345678');
    await t.tap(find.text('בדקו'));
    await t.pumpAndSettle();
    expect(find.textContaining('לא הצלחנו להגיע למרשם'), findsOneWidget);

    await t.tap(find.text('בדקו'));
    await t.pumpAndSettle();
    expect(asked, 2);
    expect(find.textContaining('לא הצלחנו להגיע למרשם'), findsNothing);
  });
}
