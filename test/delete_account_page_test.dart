import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/core/constants/legal_info.dart';

/// Google Play asks for a page where an account can be deleted without the
/// app. It repeats what the app and the policy say, so it is held to both.
void main() {
  final page = File('landing/delete-account/index.html').readAsStringSync();

  test('names the button as the profile screen names it', () {
    const label = 'מחיקת החשבון והמידע שלי';
    expect(page, contains(label));
    expect(
      File('lib/presentation/screens/shared/profile_screen.dart')
          .readAsStringSync(),
      contains(label),
    );
  });

  test('gives a way that needs no app, and says what stays', () {
    expect(page, contains('mailto:${LegalInfo.contactEmail}'));
    expect(page, contains('מה נשאר'));
    expect(page, contains('href="/legal/privacy/"'));
  });
}
