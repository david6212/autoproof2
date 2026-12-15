import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/data/models/vehicle_document.dart';
import 'package:bonnetcheck/presentation/screens/buyer/redact_document_screen.dart';

void main() {
  testWidgets('a file that is not a picture says so instead of spinning',
      (t) async {
    await t.pumpWidget(MaterialApp(
      home: RedactDocumentScreen(
        bytes: Uint8List.fromList(List.filled(64, 7)),
        type: DocumentType.values.first,
      ),
    ));
    // The decoder reports back on a real event loop, not on fake time.
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('לא הצלחנו להציג את הקובץ'), findsOneWidget);
  });
}
