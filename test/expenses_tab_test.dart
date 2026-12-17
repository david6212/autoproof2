import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/car_cost.dart';
import 'package:bonnetcheck/data/models/expense.dart';
import 'package:bonnetcheck/data/models/service_record.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/repositories/expense_repository.dart';
import 'package:bonnetcheck/data/repositories/vehicle_repository.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/add_expense_screen.dart';
import 'package:bonnetcheck/presentation/widgets/vehicle/expenses_tab.dart';

/// The expenses tab and its form (12/2026).
void main() {
  final today = DateTime(2026, 12, 17);

  Expense e(int amount, DateTime date,
          {ExpenseType type = ExpenseType.parking, int? km, double? litres}) =>
      Expense(
        id: '$amount',
        type: type,
        date: date,
        amount: amount,
        km: km,
        litres: litres,
        createdAt: date,
      );

  ServiceRecord s(String id, int cost, DateTime date,
          {String? corrects, ServiceType type = ServiceType.routine}) =>
      ServiceRecord(
        id: id,
        type: type,
        title: 'טיפול $id',
        date: date,
        km: 1,
        cost: cost,
        addedByOwnerId: 'me',
        createdAt: date,
        correctsServiceId: corrects,
      );

  group('what the car cost', () {
    test('the garage bill is part of it', () {
      final all = CarCost.all(
        [e(100, DateTime(2026, 12, 1))],
        [
          s('a', 900, DateTime(2026, 12, 2)),
          s('free', 0, DateTime(2026, 12, 3)),
          s('ins', 400, DateTime(2026, 12, 4), type: ServiceType.insurance),
        ],
      );
      expect(CarCost.total(all), 1400);
      expect(CarCost.byType(all), [
        (null, 900),
        (ExpenseType.insurance, 400),
        (ExpenseType.parking, 100),
      ]);
    });

    test('a corrected bill is counted once', () {
      final all = CarCost.all(const [], [
        s('a', 9000, DateTime(2026, 12, 2)),
        s('b', 900, DateTime(2026, 12, 2), corrects: 'a'),
      ]);
      expect(CarCost.total(all), 900);
    });
  });

  test('a refuel without an odometer still burned its fuel', () {
    Expense f(int day, {int? km, double? litres}) =>
        e(1, DateTime(2026, 3, day),
            type: ExpenseType.fuel, km: km, litres: litres);
    expect(
        ExpenseRepository.consumptionPer100Km([
          f(1, km: 50000, litres: 40),
          f(5, litres: 40), // no reading
          f(9, km: 51000, litres: 40),
        ]),
        closeTo(8, 0.001));
    // No litres on one of them: that stretch cannot be known.
    expect(
        ExpenseRepository.consumptionPer100Km([
          f(1, km: 50000, litres: 40),
          f(5),
          f(9, km: 51000, litres: 40),
        ]),
        isNull);
  });

  test('amounts as people write them', () {
    expect(parseShekels('243.50'), 244);
    expect(parseShekels('243,5'), 244);
    expect(parseShekels('1,200'), 1200);
    expect(parseShekels('1,200.4'), 1200);
    expect(parseShekels(''), isNull);
  });

  group('on screen', () {
    late FakeFirebaseFirestore db;
    final vehicle = Vehicle(
      id: 'v1',
      plate: '12345678',
      ownerId: 'me',
      currentKm: 70000,
      createdAt: DateTime(2024),
    );

    Future<void> pump(
      WidgetTester t,
      Widget child, {
      List<Expense> expenses = const [],
      List<ServiceRecord> services = const [],
      bool servicesFail = false,
      Size size = const Size(400, 2000),
      double scale = 1,
    }) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      db = FakeFirebaseFirestore();
      await db.doc('vehicles/v1').set(vehicle.toFirestore());
      for (final x in expenses) {
        await db.doc('vehicles/v1/expenses/${x.id}').set(x.toFirestore());
      }
      await t.pumpWidget(ProviderScope(
        overrides: [
          expenseRepositoryProvider
              .overrideWithValue(ExpenseRepository(firestore: db)),
          vehicleRepositoryProvider
              .overrideWithValue(VehicleRepository(firestore: db)),
          vehicleServicesProvider('v1').overrideWith((ref) => servicesFail
              ? Stream.error('offline')
              : Stream.value(services)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (context, c) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: Directionality(
                textDirection: TextDirection.rtl, child: c!),
          ),
          home: Consumer(builder: (_, ref, __) {
            ref.watch(vehicleProvider('v1'));
            return Scaffold(body: child);
          }),
        ),
      ));
      await t.pumpAndSettle();
    }

    final tab = ExpensesTab(vehicle: vehicle, today: today);
    final some = [
      e(120, DateTime(2026, 12, 3)),
      e(80, DateTime(2026, 11, 3)),
      e(50, DateTime(2025, 6, 3)),
    ];

    testWidgets('one month at a time, and back', (t) async {
      await pump(t, tab,
          expenses: some, services: [s('a', 900, DateTime(2026, 12, 5))]);
      expect(find.text('דצמבר 2026'), findsOneWidget);
      expect(find.text('1,020 ₪'), findsOneWidget);
      expect(find.text('טיפול a'), findsOneWidget);
      await t.tap(find.byTooltip('החודש הקודם'));
      await t.pumpAndSettle();
      expect(find.text('נובמבר 2026'), findsOneWidget);
      expect(find.text('80 ₪'), findsWidgets);
      expect(find.text('טיפול a'), findsNothing);
      await t.tap(find.byTooltip('החודש הבא'));
      await t.pumpAndSettle();
      expect(
          t
              .widget<IconButton>(find.widgetWithIcon(
                  IconButton, Icons.chevron_right))
              .onPressed,
          isNull,
          reason: 'nothing after today');
    });

    testWidgets('a whole year', (t) async {
      await pump(t, tab, expenses: some);
      await t.tap(find.text('שנה'));
      await t.pumpAndSettle();
      expect(find.text('200 ₪'), findsWidgets);
      expect(find.textContaining('ממוצע של 100 ₪'), findsOneWidget);
      await t.tap(find.byTooltip('השנה הקודמת'));
      await t.pumpAndSettle();
      expect(find.text('2025'), findsOneWidget);
      expect(find.text('50 ₪'), findsWidgets);
    });

    testWidgets('tapping a column opens its month', (t) async {
      await pump(t, tab, expenses: some);
      await t.tap(find.text('נובמבר'));
      await t.pumpAndSettle();
      expect(find.text('נובמבר 2026'), findsOneWidget);
    });

    testWidgets('a total missing the garage bills says so', (t) async {
      await pump(t, tab, expenses: some, servicesFail: true);
      expect(find.textContaining('לא כלולות בסכום'), findsOneWidget);
    });

    testWidgets('empty is an invitation', (t) async {
      await pump(t, tab);
      expect(find.text('עוד לא נרשמו הוצאות'), findsOneWidget);
    });

    testWidgets('deleting lives inside the entry, and asks', (t) async {
      await pump(t, tab, expenses: [some.first]);
      expect(find.byTooltip('מחקו'), findsNothing);
      await t.tap(find.text('03/12/2026'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('מחקו'));
      await t.pumpAndSettle();
      await t.tap(find.text('מחקו'));
      await t.pumpAndSettle();
      expect(
          (await db.collection('vehicles/v1/expenses').get()).docs, isEmpty);
    });

    testWidgets('agorot are rounded, not multiplied by a hundred', (t) async {
      await pump(t, const AddExpenseScreen(vehicleId: 'v1'));
      await t.enterText(find.byType(TextField).first, '243.50');
      await t.pump();
      expect(find.text('יישמר 244 ₪'), findsOneWidget);
      await t.enterText(
          find.widgetWithText(TextField, 'ליטרים'), '38,5');
      await t.enterText(
          find.widgetWithText(TextField, 'ק"מ במד'), '71000');
      await t.tap(find.text('שמרו'));
      await t.pumpAndSettle();
      final saved =
          (await db.collection('vehicles/v1/expenses').get()).docs.single;
      expect(saved['amount'], 244);
      expect(saved['litres'], 38.5);
      expect((await db.doc('vehicles/v1').get())['odometerKm'], 71000);
    });

    testWidgets('a slip in the odometer does not move the reminders',
        (t) async {
      await pump(t, const AddExpenseScreen(vehicleId: 'v1'));
      await t.enterText(find.byType(TextField).first, '200');
      await t.enterText(
          find.widgetWithText(TextField, 'ק"מ במד'), '710000');
      await t.tap(find.text('שמרו'));
      await t.pumpAndSettle();
      expect((await db.doc('vehicles/v1').get()).data()!['odometerKm'], isNull);
    });

    for (final year in [false, true]) {
      testWidgets('fits a narrow phone with large text, year: $year',
          (t) async {
        await pump(t, tab,
            size: const Size(320, 2400),
            scale: 1.5,
            expenses: [...some, e(1234567, DateTime(2026, 12, 9))]);
        if (year) {
          await t.tap(find.text('שנה'));
          await t.pumpAndSettle();
        }
        expect(t.takeException(), isNull);
      });
    }
  });
}
