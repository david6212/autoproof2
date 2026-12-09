import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/constants/legal_docs.dart';
import 'package:bonnetcheck/data/models/service_record.dart';
import 'package:bonnetcheck/data/models/vehicle_document.dart';
import 'package:bonnetcheck/presentation/screens/buyer/redact_document_screen.dart';
import 'package:bonnetcheck/presentation/widgets/documented_history_card.dart';
import 'package:bonnetcheck/presentation/widgets/receipt_viewer.dart';
import 'package:bonnetcheck/presentation/widgets/service_timeline.dart';

/// Receipts a buyer can see (12/2026). The rules half is executed in
/// test/rules/receipt_sharing.mjs; this is the half a person sees.
void main() {
  Widget host(Widget child) => MaterialApp(
        theme: AppTheme.light,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );

  ServiceRecord rec({
    String id = 's1',
    bool hasReceipt = true,
    bool shared = false,
  }) =>
      ServiceRecord(
        id: id,
        type: ServiceType.routine,
        title: 'טיפול 60,000',
        date: DateTime(2026, 3, 4),
        km: 60000,
        addedByOwnerId: 'u1',
        createdAt: DateTime(2026, 3, 4),
        hasReceipt: hasReceipt,
        receiptShared: shared,
      );

  group('the model', () {
    test('off unless the record says on, and old records say nothing', () {
      expect(ServiceRecord.fromFirestore({'hasReceipt': true}, 'a').receiptShared,
          isFalse);
      expect(rec().toFirestore().containsKey('receiptShared'), isFalse);
      expect(rec(shared: true).toFirestore()['receiptShared'], isTrue);
    });

    test('a switch without an image behind it shows a buyer nothing', () {
      expect(rec(hasReceipt: false, shared: true).buyerCanSeeReceipt, isFalse);
      expect(rec(shared: true).buyerCanSeeReceipt, isTrue);
    });

    test('an edit keeps the switch where it was', () {
      final e = rec(shared: true).edited(
        type: ServiceType.routine,
        title: 'x',
        date: DateTime(2026, 3, 4),
        km: 60000,
        cost: 0,
        at: DateTime(2026, 4, 1),
      );
      expect(e.receiptShared, isTrue);
    });
  });

  group('the buyer', () {
    testWidgets('can open only a receipt the seller chose to show',
        (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(host(ServiceTimeline(
        records: [rec(id: 'shown', shared: true), rec(id: 'private')],
        onOpenSharedReceipt: (r) => opened.add(r.id),
      )));
      expect(find.text('תמונת החשבונית'), findsOneWidget);
      // Nothing that edits or toggles reaches a buyer's copy.
      expect(find.byType(Switch), findsNothing);
      expect(find.text('ערכו'), findsNothing);
      await tester.tap(find.text('תמונת החשבונית'));
      expect(opened, ['shown']);
    });

    test('the summary says the seller chose, so the rest are not read as '
        'missing', () {
      expect(receiptSummary([rec(), rec(hasReceipt: false)]), isNull);
      expect(
        receiptSummary([rec(shared: true), rec(), rec(hasReceipt: false)]),
        '1 מתוך 3 טיפולים עם תמונת חשבונית · המוכר בחר אילו להציג',
      );
    });

    test('the caption says who attached it and that nobody checked it', () {
      final c = ReceiptViewerScreen.captionFor(rec(shared: true),
          buyerCopy: true);
      expect(c, contains('המוכר צירף'));
      expect(c, contains('לא אימתה אותה מול המוסך'));
      // Never a claim that the receipt is genuine.
      expect(c, isNot(contains('מאומת')));
    });

    test('the buyer path reads the shared copy, never the original', () {
      final viewer =
          File('lib/presentation/widgets/receipt_viewer.dart').readAsStringSync();
      expect(viewer, contains('sharedReceiptBytes'));
      final repo = File('lib/data/repositories/service_repository.dart')
          .readAsStringSync();
      final shared = repo.substring(repo.indexOf('_sharedReceipt('),
          repo.indexOf('Future<void> shareReceipt'));
      expect(shared, contains(".doc('shared')"));
    });
  });

  group('the owner', () {
    testWidgets('sees a switch on a record with a receipt, off by default',
        (tester) async {
      final calls = <bool>[];
      await tester.pumpWidget(host(ServiceTimeline(
        records: [rec(), rec(id: 'none', hasReceipt: false)],
        onOpenReceipt: (_) {},
        onToggleReceiptShare: (_, v) => calls.add(v),
      )));
      expect(find.byType(Switch), findsOneWidget);
      expect(find.text('החשבונית פרטית'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      expect(calls, [true]);
    });

    testWidgets('a shown receipt says which copy is shown', (tester) async {
      await tester.pumpWidget(host(ServiceTimeline(
        records: [rec(shared: true)],
        onOpenReceipt: (_) {},
        onToggleReceiptShare: (_, __) {},
      )));
      expect(find.textContaining('בעותק שבו הסתרתם פרטים'), findsOneWidget);
      expect(
        ReceiptViewerScreen.captionFor(rec(shared: true), buyerCopy: false),
        contains('המקור, והוא נשאר אצלכם'),
      );
    });

    test('sharing always passes through the redaction screen', () {
      final screen = File('lib/presentation/screens/buyer/vehicle_detail_screen.dart')
          .readAsStringSync();
      final flow = screen.substring(
          screen.indexOf('Future<void> _toggleReceiptShare'),
          screen.indexOf('@override', screen.indexOf('Future<void> _toggleReceiptShare')));
      final redact = flow.indexOf('RedactDocumentScreen(');
      final share = flow.indexOf('repo.shareReceipt(');
      expect(redact, greaterThan(0));
      expect(share, greaterThan(redact));
    });

    test('the redaction screen names what is on an invoice', () {
      final hint = RedactDocumentScreen.hintFor(DocumentType.receipt);
      expect(hint, contains('שם, טלפון וכתובת'));
      expect(hint, contains('הקונה יראה'));
    });

    test('a handover stops showing what the previous owner shared', () {
      final transfer = File('lib/data/repositories/transfer_repository.dart')
          .readAsStringSync();
      expect(transfer, contains("where('receiptShared', isEqualTo: true)"));
      expect(transfer, contains("collection('file').doc('shared')"));
    });
  });

  test('the privacy policy says what is shown, to whom and until when', () {
    final all = LegalDocs.all
        .firstWhere((d) => d.id == LegalDocs.privacy)
        .sections
        .expand((s) => s.paragraphs)
        .join(' ');
    expect(all, contains('בחשבוניות טיפול'));
    expect(all, contains('ורק העותק הזה מוצג'));
    expect(all, contains('מסירת הרכב לבעלים חדשים מוחקת את העותק'));
  });
}
