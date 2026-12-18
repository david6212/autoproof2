import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/utils/thousands_input_formatter.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/create_listing_provider.dart';
import 'package:bonnetcheck/presentation/providers/seller_verification_provider.dart';
import 'package:bonnetcheck/presentation/screens/seller/create_listing_screen.dart';

import 'car_compare_test.dart' show gov;

/// The registry already answered: the flow starts with a car in hand.
class _WithCar extends SellerVerificationController {
  @override
  SellerVerificationState build() =>
      SellerVerificationState(carData: gov(lastTestKm: 61200));
}

void main() {
  group('ThousandsInputFormatter', () {
    const f = ThousandsInputFormatter();
    TextEditingValue type(String text) => f.formatEditUpdate(
          TextEditingValue.empty,
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );

    test('groups thousands and keeps only digits', () {
      expect(type('95000').text, '95,000');
      expect(type('1234567').text, '1,234,567');
      expect(type('9a5').text, '95');
      expect(type('').text, '');
      expect(type('0').text, '0', reason: 'zero km is a real reading');
      expect(type('007').text, '7');
    });

    test('the caret stays after the digit just typed', () {
      // "95,000" with a 1 typed after the 9 → "915,000", caret after the 1.
      final v = f.formatEditUpdate(
        const TextEditingValue(text: '95,000'),
        const TextEditingValue(
          text: '915,000',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      expect(v.text, '915,000');
      expect(v.selection.baseOffset, 2);
    });
  });

  group('the controller', () {
    ProviderContainer container() {
      final c = ProviderContainer(overrides: [
        sellerVerificationControllerProvider.overrideWith(_WithCar.new),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('a formatted price is stored as a number', () {
      final c = container();
      c.read(createListingControllerProvider.notifier)
        ..setPrice('95,000')
        ..setKm('64,000');
      final s = c.read(createListingControllerProvider);
      expect(s.price, '95000');
      expect(s.km, '64000');
    });

    test('says which details are missing, in form order', () {
      final c = container();
      final n = c.read(createListingControllerProvider.notifier);
      expect(n.missingDetails, ['מחיר', 'קילומטראז\'', 'יד', 'אזור']);
      n
        ..setPrice('95000')
        ..setHand(2);
      expect(n.missingDetails, ['קילומטראז\'', 'אזור']);
      n
        ..setKm('0')
        ..setArea('רמת גן');
      expect(n.missingDetails, isEmpty);
      expect(n.detailsValid, isTrue,
          reason: 'nothing missing and valid must agree');
    });

    test('goTo only goes back', () {
      final c = container();
      final n = c.read(createListingControllerProvider.notifier);
      n.goTo(2);
      expect(c.read(createListingControllerProvider).step, 0,
          reason: 'a later step is past a gate');
      n
        ..next()
        ..next()
        ..next();
      n.goTo(1);
      expect(c.read(createListingControllerProvider).step, 1);
    });
  });

  group('the screen', () {
    late ProviderContainer c;

    Future<void> open(WidgetTester t, {int step = 1}) async {
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      c = ProviderContainer(overrides: [
        sellerVerificationControllerProvider.overrideWith(_WithCar.new),
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        currentUserModelProvider.overrideWith((ref) async => null),
      ]);
      addTearDown(c.dispose);
      final n = c.read(createListingControllerProvider.notifier);
      if (step >= 3) {
        n
          ..setPrice('98000')
          ..setKm('64000')
          ..setHand(2)
          ..setArea('רמת גן');
      }
      for (var i = 0; i < step; i++) {
        n.next();
      }
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: CreateListingScreen(),
          ),
        ),
      ));
      await t.pump();
    }

    testWidgets('the progress bar names the step', (t) async {
      await open(t);
      expect(find.text('שלב 2 מתוך 4 · מחיר ופרטים'), findsOneWidget);
    });

    testWidgets('a greyed-out continue says what it is waiting for',
        (t) async {
      await open(t);
      expect(find.text('כדי להמשיך, מלאו מחיר, קילומטראז\', יד ואזור'),
          findsOneWidget);

      await t.enterText(find.widgetWithText(TextField, 'מחיר'), '98000');
      await t.pump();
      expect(find.text('98,000'), findsOneWidget,
          reason: 'the price is shown grouped');
      expect(c.read(createListingControllerProvider).price, '98000');
      expect(find.text('כדי להמשיך, מלאו קילומטראז\', יד ואזור'),
          findsOneWidget);
    });

    testWidgets('the review offers a way back to each part', (t) async {
      await open(t, step: 3);
      expect(find.text('עריכה'), findsNWidgets(3));
      expect(find.textContaining('המודעה נשמרת על חשבון'), findsOneWidget,
          reason: 'a guest is told why the button says to sign in');
      expect(find.text('יתווספו כשהעלאת תמונות תיפתח'), findsOneWidget,
          reason: 'not a bare "0" while uploads are off');

      await t.tap(find.text('עריכה').at(1));
      await t.pump();
      expect(c.read(createListingControllerProvider).step, 1);
      expect(find.text('פרטי הרכב'), findsOneWidget);
      expect(find.text('98,000'), findsOneWidget,
          reason: 'the field comes back formatted, not as a bare number');
    });

    testWidgets('with uploads off, the photo step says so in a card',
        (t) async {
      await open(t, step: 2);
      expect(find.text('העלאת תמונות אינה זמינה כרגע'), findsOneWidget);
      expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
    });
  });
}
