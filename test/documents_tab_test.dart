import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/utils/document_redactor.dart';
import 'package:bonnetcheck/data/models/vehicle_document.dart';
import 'package:bonnetcheck/data/repositories/document_repository.dart';
import 'package:bonnetcheck/presentation/widgets/vehicle/documents_view.dart';

/// The documents tab (12/2026).
void main() {
  VehicleDocument d(String id, DocumentType type,
          {bool shared = false, String? title, int redacted = 0}) =>
      VehicleDocument(
        id: id,
        type: type,
        title: title ?? type.label,
        isSharedWithBuyers: shared,
        uploadedByOwnerId: 'me',
        uploadedAt: DateTime(2026, 12, 3),
        redactedAreas: redacted,
      );

  Widget host(
    List<VehicleDocument> docs, {
    bool listed = false,
    double scale = 1,
    void Function(DocumentType)? onAdd,
    void Function(VehicleDocument, String)? onRename,
  }) =>
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: DocumentsView(
                vehicleId: 'v1',
                isListed: listed,
                documents: docs,
                onAdd: onAdd ?? (_) {},
                onToggleShare: (_, __) {},
                onRename: onRename ?? (_, __) {},
                onDelete: (_) {},
              ),
            ),
          ),
        ),
      );

  void tall(WidgetTester t, {double width = 500}) {
    t.view.physicalSize = Size(width, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  test('who can see them depends on the car being for sale', () {
    String v(List<VehicleDocument> docs, bool listed) =>
        DocumentsView.visibility(docs, listed: listed);
    final private = d('a', DocumentType.licence);
    final shown = d('b', DocumentType.inspectionReport, shared: true);
    expect(v([private], true), 'רק אתם רואים את המסמכים');
    expect(v([private, shown], true), 'מסמך אחד מוצג עכשיו לקונים');
    expect(v([private, shown], false), contains('אף קונה לא רואה עכשיו'));
  });

  testWidgets('it offers the kinds that are missing, and only those',
      (t) async {
    tall(t);
    DocumentType? asked;
    await t.pumpWidget(
        host([d('a', DocumentType.licence)], onAdd: (x) => asked = x));
    expect(find.widgetWithText(ListTile, 'רישיון רכב'), findsNothing);
    await t.tap(find.widgetWithText(ListTile, 'פוליסת ביטוח'));
    expect(asked, DocumentType.insurance);
  });

  testWidgets('a row tells two of the same kind apart', (t) async {
    tall(t);
    await t.pumpWidget(host([
      d('a', DocumentType.insurance, title: 'מקיף 2027', redacted: 1),
      d('b', DocumentType.insurance, redacted: 2),
    ]));
    expect(find.text('פוליסת ביטוח · נשמר ב-03/12/2026 · אזור אחד הושחר'),
        findsOneWidget);
    expect(find.text('נשמר ב-03/12/2026 · 2 אזורים הושחרו'), findsOneWidget);
  });

  testWidgets('a document can be renamed, but not to nothing', (t) async {
    tall(t);
    String? name;
    await t.pumpWidget(host([d('a', DocumentType.insurance)],
        onRename: (_, n) => name = n));
    await t.tap(find.text('שנו שם'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '  ');
    await t.tap(find.text('שמרו'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.enterText(find.byType(TextField), ' מקיף 2027 ');
    await t.tap(find.text('שמרו'));
    await t.pumpAndSettle();
    expect(name, 'מקיף 2027');
  });

  testWidgets('nothing overflows on a narrow phone with large text',
      (t) async {
    tall(t, width: 320);
    await t.pumpWidget(host([
      d('a', DocumentType.purchaseContract, shared: true, redacted: 3),
      d('b', DocumentType.other, title: 'אישור על החלפת מנוע מהמוסך המורשה'),
    ], scale: 1.5));
    expect(t.takeException(), isNull);
  });

  test('the scan and its record come and go together', () async {
    final db = FakeFirebaseFirestore();
    final repo = DocumentRepository(firestore: db);
    final photo = DocumentRedactor.prepare(
        Uint8List.fromList(img.encodeJpg(img.Image(width: 40, height: 40))),
        const [])!;
    final id = await repo.saveDocument(
      uid: 'me',
      vehicleId: 'v1',
      redacted: photo,
      type: DocumentType.licence,
      title: 'רישיון רכב',
    );
    final file = db.doc('vehicles/v1/documents/$id/file/blob');
    expect((await file.get()).exists, isTrue);
    final saved = (await repo.watchDocuments('v1').first).single;
    expect(saved.isSharedWithBuyers, isFalse);

    await repo.rename('v1', id, ' רישיון 2027 ');
    expect((await repo.watchDocuments('v1').first).single.title, 'רישיון 2027');

    await repo.deleteDocument('v1', saved);
    expect((await file.get()).exists, isFalse);
    expect(await repo.watchDocuments('v1').first, isEmpty);
  });
}
