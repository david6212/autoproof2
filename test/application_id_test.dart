import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Android id lives in five places. If one drifts, the build still
/// succeeds and sign-in fails on the phone.
void main() {
  const id = 'com.bonnetcheck.app';
  String read(String p) => File(p).readAsStringSync();

  test('gradle, the activity and Firebase name one Android app', () {
    final gradle = read('android/app/build.gradle.kts');
    expect(gradle, contains('namespace = "$id"'));
    expect(gradle, contains('applicationId = "$id"'));
    expect(
      read('android/app/src/main/kotlin/com/bonnetcheck/app/MainActivity.kt'),
      startsWith('package $id'),
    );

    final clients = (jsonDecode(read('android/app/google-services.json'))
        as Map)['client'] as List;
    final client = clients.singleWhere((c) =>
        c['client_info']['android_client_info']['package_name'] == id) as Map;
    final appId = client['client_info']['mobilesdk_app_id'] as String;
    expect(read('lib/firebase_options.dart'), contains("appId: '$appId'"));
    expect(read('firebase.json'), contains(appId));
  });

  test('Google sign-in is registered for the release key', () {
    // Only the debug key was, once, and it failed in every released APK.
    final json = read('android/app/google-services.json');
    expect(json, contains('f0192dd94a96a23f6ee8f51c4dc43064d5c8c01c'));
  });
}
