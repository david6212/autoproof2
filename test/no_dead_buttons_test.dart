import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A button whose handler is empty looks exactly like one that works.
///
/// "המודעה הוסרה" carried one for months: an appeal button that did nothing,
/// under text describing a removal-by-reports process the app never had, on
/// a route nothing linked to. The screen is gone (0.9.38); this keeps the
/// shape of the mistake from coming back. A control that is not ready is
/// disabled (`onPressed: null`) or not shown.
void main() {
  test('no control in lib has an empty handler', () {
    final empty = RegExp(r'on(Pressed|Tap|Changed|Selected)\s*:\s*\([^)]*\)\s*\{\s*\}');
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (empty.hasMatch(lines[i])) hits.add('${f.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty);
  });

  test('the screen describing a removal-by-reports process stays gone', () {
    // Only a seller can change their listing's status (firestore.rules,
    // cars/{carId} update), so nothing removes a listing on reports.
    final router = File('lib/app/router.dart').readAsStringSync();
    expect(router, isNot(contains('/seller/removed')));
  });
}
