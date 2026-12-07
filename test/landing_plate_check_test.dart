import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/core/constants/api_constants.dart';

/// The plate check on the landing page (07/12/2026).
///
/// It is plain JavaScript outside the Flutter app, so none of the app's own
/// tests see it. These pin the promises printed beside the field — the number
/// is not kept anywhere — and that it asks the same registry the app does.
void main() {
  final html = File('landing/index.html').readAsStringSync();
  final js = File('landing/plate-check.js').readAsStringSync();
  // Comments explain what the code must not do, and name the things it avoids.
  final code = js
      .split('\n')
      .where((l) => !l.trimLeft().startsWith('//'))
      .join('\n');

  test('the page loads it as a file, not inline (the CSP refuses inline)', () {
    expect(html, contains('<script src="/plate-check.js" defer></script>'));
  });

  test('the promise is on the page', () {
    expect(html, contains('המספר לא נשמר'));
    expect(html, contains('בלי הרשמה'));
  });

  test('the plate is never stored or put in the address', () {
    for (final sink in [
      'localStorage',
      'sessionStorage',
      'document.cookie',
      'pushState',
      'replaceState',
      'location.hash',
      'location.search',
      'location.href',
      'indexedDB',
      'gtag',
    ]) {
      expect(code.contains(sink), isFalse, reason: sink);
    }
    // The form must not navigate: a GET submit would put the plate in the URL.
    expect(code, contains('e.preventDefault()'));
  });

  test('registry text is written as text, never as markup', () {
    // innerHTML appears once, for the fixed icon table.
    expect('innerHTML'.allMatches(code).length, 1);
    expect(code, contains('s.innerHTML = ICONS[name]'));
  });

  test('it asks the same registry, through the same proxy, as the app', () {
    expect(code, contains(ApiConstants.govProxyHost));
    for (final id in [
      ApiConstants.vehicleResourceId,
      ApiConstants.vehicleHistoryResourceId,
      ApiConstants.openRecallResourceId,
      ApiConstants.offRoadResourceId,
    ]) {
      expect(code, contains(id));
    }
  });

  test('zero kilometres is never shown as a reading', () {
    expect(code, contains('Number(h.kilometer_test_aharon) > 0'));
    expect(code, contains('טרם נרשמה קריאה'));
  });

  test('plates are grouped the way they are printed', () {
    // 8 digits 123-45-678; 7 digits 12-345-67 (see PlateFormatter).
    expect(code, contains("d.slice(0, 3) + '-' + d.slice(3, 5) + '-' + d.slice(5)"));
    expect(code, contains('i === 2 || i === 5'));
  });

  test('a dataset that did not answer is not reported as clean', () {
    expect(code, contains('לא הצלחנו'));
  });
}
