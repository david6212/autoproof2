import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/core/constants/legal_docs.dart';

/// The early sellers list on the landing page (landing/join.js), and the
/// promises its form makes. The rules themselves are executed in
/// test/rules/waitlist.mjs; this pins what only reading the files can show.
void main() {
  final page = File('landing/index.html').readAsStringSync();
  final join = File('landing/join.js').readAsStringSync();
  final check = File('landing/plate-check.js').readAsStringSync();
  final rules = File('firestore.rules').readAsStringSync();

  String code(String js) => js
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
      .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');

  List<String> quoted(String list) => RegExp(r"'([^']+)'")
      .allMatches(list)
      .map((m) => m.group(1)!)
      .toList();

  test('the page loads it as an external script (the CSP refuses inline)', () {
    expect(page, contains('<script src="/join.js" defer></script>'));
    expect(page, contains('id="join-form"'));
  });

  test('the areas in the form are exactly the ones the rules accept', () {
    final js = RegExp(r'var AREAS = \[([\s\S]*?)\];').firstMatch(join)!.group(1)!;
    final rule = RegExp(r'd\.area in \[([\s\S]*?)\]').firstMatch(rules)!.group(1)!;
    expect(quoted(js), quoted(rule));
    expect(quoted(js), hasLength(8));
  });

  test('so are the timing answers, and the page offers each of them', () {
    final js = RegExp(r'var WHEN = \[([\s\S]*?)\];').firstMatch(join)!.group(1)!;
    final rule = RegExp(r'd\.when in \[([\s\S]*?)\]').firstMatch(rules)!.group(1)!;
    expect(quoted(js), quoted(rule));
    for (final w in quoted(js)) {
      expect(page, contains('name="j-when" value="$w"'), reason: w);
    }
  });

  test('the plate never reaches the form', () {
    // The page says "המספר לא נשמר". The owner card hands over make, model and
    // year — and the rules refuse any field not on their list.
    final hand = RegExp(r"new CustomEvent\('bc:join', \{([\s\S]*?)\}\)\)")
        .firstMatch(check)!
        .group(1)!;
    expect(hand, isNot(contains('plate')));
    expect(code(join), isNot(contains('plate')));
    final keys = RegExp(r'hasOnly\(\[([\s\S]*?)\]\)')
        .allMatches(rules.substring(rules.indexOf('function waitlistShape')))
        .first
        .group(1)!;
    expect(quoted(keys), isNot(contains('plate')));
    expect(page, contains('לא מספר הרישוי'));
  });

  test('consent is required, and says exactly what it agrees to', () {
    expect(join, contains("if (!f.consent.checked) return setError("));
    expect(rules, contains('d.consent == true'));
    expect(page, contains('הודעה אחת'));
    expect(page, contains('ויימחקו אחרי שנשלח אותה'));
  });

  test('the timestamp is the server\'s, which is what the rule checks', () {
    expect(join, contains("setToServerValue: 'REQUEST_TIME'"));
    expect(rules, contains('d.createdAt == request.time'));
  });

  test('nothing is kept in the browser', () {
    final c = code(join);
    for (final banned in [
      'localStorage', 'sessionStorage', 'document.cookie', 'indexedDB',
      'pushState', 'replaceState', 'location.', 'gtag', 'innerHTML',
    ]) {
      expect(c, isNot(contains(banned)), reason: banned);
    }
    expect(c, contains('e.preventDefault()'));
  });

  test('the CSP lets the page reach Firestore', () {
    final firebase = File('firebase.json').readAsStringSync();
    expect(firebase, contains('https://firestore.googleapis.com'));
  });

  test('nobody but the operator reads the list, and nobody edits it', () {
    final block = rules.substring(rules.indexOf('match /waitlist/{entryId}'));
    final body = block.substring(0, block.indexOf('allow delete'));
    expect(body, contains('allow read: if isOperator();'));
    expect(body, contains('allow update: if false;'));
  });

  test('the privacy policy says it is collected, and that it is deleted', () {
    final privacy =
        LegalDocs.all.firstWhere((d) => d.id == LegalDocs.privacy);
    final text = privacy.sections.expand((s) => s.paragraphs).join('\n');
    expect(text, contains('רשימת המוכרים הראשונים'));
    expect(text, contains('לא נשמר מספר הרישוי'));
    expect(text, contains('ונמחקים אחרי שהיא נשלחת'));
  });
}
