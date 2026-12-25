import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the Android build asks the phone for.
///
/// Two of these are removals, and a removal is easy to lose: it only exists
/// while a `tools:node="remove"` line survives in the manifest, and the SDK
/// that adds them back ships a new version every few weeks.
void main() {
  final manifest =
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  test('the advertising ID is removed, not merely unused', () {
    // Firebase Analytics merges these in on its own, and a built APK declared
    // all three — while the privacy policy says outright that the service
    // carries no advertising or ad-tracking networks, and Play's Data Safety
    // form asks about the advertising ID as its own question.
    for (final permission in [
      'com.google.android.gms.permission.AD_ID',
      'android.permission.ACCESS_ADSERVICES_ATTRIBUTION',
      'android.permission.ACCESS_ADSERVICES_AD_ID',
    ]) {
      final at = manifest.indexOf(permission);
      expect(at, greaterThan(-1), reason: '$permission is no longer removed');
      final line = manifest.substring(at, manifest.indexOf('/>', at));
      expect(line.contains('tools:node="remove"') ||
              manifest.substring(at, at + 220).contains('tools:node="remove"'),
          isTrue,
          reason: '$permission is declared without being removed');
    }
    expect(manifest, contains('xmlns:tools='),
        reason: 'tools:node needs the namespace or the merge fails');
  });

  test('location stays coarse', () {
    // The feature is "which inspection centre is nearest", answered at
    // city-block resolution. FINE is a stronger claim on somebody's
    // whereabouts than that question needs.
    expect(manifest, contains('android.permission.ACCESS_COARSE_LOCATION'));
    expect(manifest.contains('ACCESS_FINE_LOCATION'), isFalse);
  });

  test('nothing asks to read or write storage', () {
    // Documents are picked through the system picker, which needs no
    // permission, and there is nothing to write to the gallery.
    for (final gone in [
      'READ_MEDIA_IMAGES',
      'ACCESS_MEDIA_LOCATION',
    ]) {
      expect(manifest.contains(gone), isFalse, reason: gone);
    }
  });

  test('the camera is for plates, and optional', () {
    // The one permission added on purpose, for the plate scanner (12/2026).
    // Without required="false" Play hides the app from devices with no camera,
    // though every plate can also be typed.
    expect(manifest, contains('android.permission.CAMERA'));
    final features = RegExp('<uses-feature[^>]*>').allMatches(manifest);
    expect(features.length, 2);
    for (final f in features) {
      expect(f[0], contains('android:required="false"'));
    }
  });

  test('what the camera plugin asks for beyond that is removed', () {
    // It can record video, so it brings the microphone and storage with it.
    // Nothing here records.
    for (final gone in [
      'RECORD_AUDIO',
      'WRITE_EXTERNAL_STORAGE',
      'READ_EXTERNAL_STORAGE',
    ]) {
      final line = RegExp('<uses-permission[^>]*$gone[^>]*>')
          .allMatches(manifest)
          .toList();
      expect(line, hasLength(1), reason: gone);
      expect(line.single[0], contains('tools:node="remove"'), reason: gone);
    }
    final scanner =
        File('lib/presentation/screens/shared/plate_scan_screen.dart')
            .readAsStringSync();
    expect(scanner, contains('enableAudio: false'));
  });
}
