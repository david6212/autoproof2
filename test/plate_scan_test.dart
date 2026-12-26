import 'dart:io';
import 'dart:typed_data';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/constants/legal_docs.dart';
import 'package:bonnetcheck/core/utils/plate_reader.dart';
import 'package:bonnetcheck/data/models/gov_data_model.dart';
import 'package:bonnetcheck/presentation/providers/gov_api_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/check_plate_screen.dart';
import 'package:bonnetcheck/presentation/screens/shared/plate_scan_screen.dart';
import 'package:bonnetcheck/presentation/widgets/plate_scan_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reading a plate with the camera. One wrong digit is another car with a real
/// answer behind it, so most of this is about what is refused.
void main() {
  group('a plate in a line of text', () {
    test('is read however the dash came out', () {
      for (final t in [
        '123-45-678',
        '123.45.678',
        '123·45·678',
        '123 45 678',
        '123 - 45 - 678',
        '12345678',
        'IL 123-45-678',
        'IL123-45-678',
      ]) {
        expect(PlateReader.inText(t), '12345678', reason: t);
      }
      for (final t in ['12-345-67', '12•345•67', '1234567', 'IL 12 345 67']) {
        expect(PlateReader.inText(t), '1234567', reason: t);
      }
    });

    test('and other numbers are not one', () {
      for (final t in [
        '052-123-4567', // phone
        '03-1234567',
        '0521234567',
        '1,234,567', // price
        '12.03.2026', // date
        '12/345/67',
        '1234-5678',
        '123456',
        '123456789',
        'WAUZZZ12345678',
        '12345678X',
        'MAZDA',
        '',
      ]) {
        expect(PlateReader.inText(t), isNull, reason: t);
      }
    });

    test('a letter is never guessed into a digit', () {
      expect(PlateReader.inText('12-34S-67'), isNull);
      expect(PlateReader.inText('I23-45-678'), isNull);
      expect(PlateReader.inText('123-4O-678'), isNull);
    });
  });

  test('of two cars, the one being pointed at', () {
    expect(
      PlateReader.best(const [
        ReadLine('11-111-11', height: 20, offCentre: 200),
        ReadLine('22-222-22', height: 40, offCentre: 30),
        ReadLine('SKODA', height: 40, offCentre: 0),
      ]),
      '2222222',
    );
    expect(PlateReader.best(const [ReadLine('SKODA', height: 9)]), isNull);
  });

  group('several frames have to agree', () {
    test('three readings, not one', () {
      final v = PlateVote();
      expect(v.add('1234567'), isNull);
      expect(v.add(null), isNull);
      expect(v.add('1234567'), isNull);
      expect(v.add('1234567'), '1234567');
    });

    test('one slip does not stop it', () {
      final v = PlateVote();
      v.add('1234567');
      v.add('1234561');
      v.add('1234567');
      expect(v.add('1234567'), '1234567');
    });

    test('a number read two ways is not settled', () {
      final v = PlateVote();
      v.add('1234567');
      v.add('1234561');
      v.add('1234567');
      v.add('1234561');
      expect(v.add('1234567'), isNull);
      // Once the phone steadies and the slips leave the window, it is.
      expect(v.add('1234567'), isNull);
      expect(v.add('1234567'), isNull);
      expect(v.add('1234567'), '1234567');
    });
  });

  group('the strip behind the frame', () {
    // Each pixel holds its own column, so a wrong offset shows.
    Uint8List luma(int w, int h, int stride) => Uint8List.fromList([
          for (var y = 0; y < h; y++)
            for (var x = 0; x < stride; x++) x < w ? x : 255,
        ]);

    test('upright phone: the middle columns, padding left out', () {
      final s = PlateStrip.fromLuma(luma(20, 8, 24),
          width: 20, height: 8, rowStride: 24, quarterTurn: true, share: 0.4)!;
      expect((s.width, s.height), (8, 8));
      expect(s.bytes.length, 8 * 8 * 3 ~/ 2);
      expect(s.bytes.sublist(0, 8), [6, 7, 8, 9, 10, 11, 12, 13]);
      expect(s.bytes.sublist(56, 64), [6, 7, 8, 9, 10, 11, 12, 13]);
      expect(s.bytes.sublist(64).toSet(), {128});
    });

    test('phone on its side: the middle rows', () {
      final s = PlateStrip.fromLuma(luma(8, 20, 8),
          width: 8, height: 20, rowStride: 8, quarterTurn: false, share: 0.4)!;
      expect((s.width, s.height), (8, 8));
      expect(s.bytes.sublist(0, 8), [0, 1, 2, 3, 4, 5, 6, 7]);
    });

    test('a frame shorter than it claims is skipped, not read past', () {
      expect(
        PlateStrip.fromLuma(Uint8List(10),
            width: 20, height: 8, rowStride: 20, quarterTurn: true),
        isNull,
      );
    });
  });

  Widget host(Widget child, {Brightness b = Brightness.light}) => MaterialApp(
        theme: b == Brightness.light ? AppTheme.light : AppTheme.dark,
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      );

  group('the scanning screen', () {
    testWidgets('says what happens to the picture, and fits a small phone',
        (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      for (final state in PlateScanState.values) {
        await t.pumpWidget(host(PlateScanView(
          state: state,
          note: 'לא מצאנו מספר רישוי בתמונה. נסו תמונה קרובה וחדה יותר, '
              'או הקלידו את המספר.',
          onTorch: () {},
          onZoom: () {},
          onType: () {},
          onGallery: () {},
        )));
        expect(t.takeException(), isNull, reason: '$state');
        // Typing is always one tap away.
        expect(find.text('הקלדת המספר'), findsOneWidget);
      }
      await t.pumpWidget(host(const PlateScanView(state: PlateScanState.live)));
      expect(find.textContaining('לא נשמרת'), findsOneWidget);
      expect(find.textContaining('רכיב הקריאה של Google'), findsOneWidget);
    });

    testWidgets('a refused camera offers the settings', (t) async {
      var opened = 0;
      await t.pumpWidget(host(PlateScanView(
          state: PlateScanState.denied, onSettings: () => opened++)));
      await t.tap(find.text('פתחו את ההגדרות'));
      expect(opened, 1);
    });
  });

  testWidgets('the button hands over what was read, and nothing on a retreat',
      (t) async {
    final got = <String>[];
    String? answer;
    await t.pumpWidget(host(Scaffold(
      body: PlateScanButton(onPlate: got.add, scan: (_) async => answer),
    )));
    await t.tap(find.byType(PlateScanButton));
    await t.pump();
    expect(got, isEmpty);
    answer = '1234567';
    await t.tap(find.byType(PlateScanButton));
    await t.pump();
    expect(got, ['1234567']);
  });

  testWidgets('a scanned number is asked about at once, with a request to '
      'compare it that goes when the number is retyped', (t) async {
    t.view.physicalSize = const Size(420, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final asked = <String>[];
    await t.pumpWidget(ProviderScope(
      overrides: [
        govDataForPlateProvider.overrideWith((ref, plate) async {
          asked.add(plate);
          return GovData.fromApi(
              {'tozeret_nm': 'מאזדה', 'kinuy_mishari': 'CX-5'});
        }),
      ],
      child: host(const CheckPlateScreen(
          initialPlate: '1234567', autoCheck: true, scanned: true)),
    ));
    await t.pumpAndSettle();
    expect(asked, ['1234567']);
    expect(find.textContaining('נקרא מהמצלמה'), findsOneWidget);

    await t.enterText(find.byType(TextField), '7654321');
    await t.tap(find.text('בדקו'));
    await t.pumpAndSettle();
    expect(asked.last, '7654321');
    expect(find.textContaining('נקרא מהמצלמה'), findsNothing);
  });

  test('the privacy policy says what the camera is for and who hears of it', () {
    // Google's terms for the component ask for this, and the scanner's own
    // screen already says it. The two must not drift apart.
    final policy = LegalDocs.byId(LegalDocs.privacy)!
        .sections
        .expand((s) => s.paragraphs)
        .firstWhere((p) => p.startsWith('מצלמה:'));
    for (final said in ['נקראת בטלפון', 'לא את התמונה', 'Google']) {
      expect(policy, contains(said));
      expect(PlateScanView.privacyLine, contains(said));
    }
    expect(policy, contains('אינה נשלחת ואינה נשמרת אצלנו'));
    expect(policy, contains('ML Kit'));
    expect(policy, contains('מזהה התקנה'));
  });

  test('refusing the camera is not answered by asking again', () {
    // The permission dialog ends in `resumed` like any return to the app, and
    // opening the camera there asked a second time straight after a "no".
    final scanner =
        File('lib/presentation/screens/shared/plate_scan_screen.dart')
            .readAsStringSync();
    expect(scanner, contains('AppLifecycleState.resumed && _left'));
  });

  test('a camera that opens after the app was left is let go', () {
    // `paused` arrived while the camera was still opening, found nothing to
    // close, and the stream then started behind the person's back.
    final scanner =
        File('lib/presentation/screens/shared/plate_scan_screen.dart')
            .readAsStringSync();
    expect('if (!mounted || leaves != _leaves)'.allMatches(scanner).length, 2);
    expect(scanner, contains('if (stale && mounted && !_left)'));
  });

  test('the plate never reaches an address, a log or a file', () {
    final scanner =
        File('lib/presentation/screens/shared/plate_scan_screen.dart')
            .readAsStringSync();
    for (final word in ['print(', 'Firestore', 'analytics', 'takePicture']) {
      expect(scanner.contains(word), isFalse, reason: word);
    }
    // The picker's copy of a gallery picture goes once it is read.
    expect(scanner, contains('.delete()'));
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      expect(f.readAsStringSync().contains(r'/check?plate=$'), isFalse,
          reason: f.path);
    }
  });
}
