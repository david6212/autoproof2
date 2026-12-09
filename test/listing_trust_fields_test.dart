import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/data/models/service_record.dart';

/// The second pass of the 24/09 scan: the receipt, and the fields a buyer
/// trusts on a listing.
///
/// Both are the same shape of mistake. A document that says something a buyer
/// relies on was writable by the person it describes, and a file that a
/// document promised was private was reachable by anybody who could read the
/// document.
void main() {
  final rules = File('firestore.rules').readAsStringSync();

  String slice(String from, String to) {
    final a = rules.indexOf(from);
    if (a < 0) throw StateError('firestore.rules has no $from');
    final b = rules.indexOf(to, a + from.length);
    return b < 0 ? rules.substring(a) : rules.substring(a, b);
  }

  group('SEC-03 — the invoice is not published with the history', () {
    test('the record is still readable to a buyer', () {
      // The point of a passport. Removing this would fix the leak by deleting
      // the feature.
      final services = slice('match /services/{serviceId} {', 'allow create');
      expect(services, contains('isListed == true'));
    });

    test('the original under it is owner-only, with no listed branch', () {
      // Until 12/2026 the whole `file` subcollection had no listed branch.
      // Since then ONE file has one: `shared`, the copy the owner redacted
      // and chose to show. The original — `blob`, with the name and address
      // on it — must still have none, and that is what this pins.
      final file = slice('match /services/{serviceId}/file/{blobId} {', '}');
      final branches = file.split('allow ').skip(1).toList();

      final owner = branches.where((b) => !b.contains('isListed')).toList();
      expect(owner, hasLength(1));
      expect(owner.single, contains('ownerId == request.auth.uid'));

      final listed = branches.where((b) => b.contains('isListed')).toList();
      expect(listed, hasLength(1),
          reason: 'exactly one way in for a buyer, and it is read-only');
      expect(listed.single, startsWith('read:'));
      expect(listed.single, contains("blobId == 'shared'"),
          reason: 'a listed car must not publish the invoice behind the record');
      expect(listed.single, contains("get('receiptShared', false) == true"),
          reason: 'and the redacted copy only while its owner shows it');
      expect(listed.single, contains('isSignedIn()'));
      expect(listed.single.contains("'blob'"), isFalse);
    });

    test('nothing writes a download URL into a public document any more', () {
      // Comment-stripped: both files explain in a comment what was removed and
      // why, and a check that could not tell an explanation from a call site
      // would force the explanation out — which is how the reason gets lost.
      String code(String src) => src
          .split(RegExp('[\r\n]+'))
          .where((l) => !l.trimLeft().startsWith('//'))
          .join(' ');

      final model = File('lib/data/models/service_record.dart').readAsStringSync();
      expect(code(model).contains('receiptUrl'), isFalse);
      expect(model, contains('hasReceipt'));

      final storage =
          File('lib/data/repositories/storage_repository.dart').readAsStringSync();
      expect(code(storage).contains('uploadServiceReceipt'), isFalse,
          reason: 'the Storage path is gone, not merely unused');
      expect(storage, contains('was removed on 26/09'),
          reason: 'and the reason stays where the next reader will look');
    });

    test('a record carries a flag, never a link', () {
      final record = ServiceRecord(
        id: 's1',
        type: ServiceType.repair,
        title: 'החלפת רפידות',
        date: DateTime(2026, 4, 1),
        km: 90000,
        hasReceipt: true,
        addedByOwnerId: 'u1',
        createdAt: DateTime(2026, 4, 1),
      ).toFirestore();

      expect(record['hasReceipt'], isTrue);
      expect(record.keys.any((k) => k.toLowerCase().contains('url')), isFalse);
    });

    test('the buyer-facing timeline has no way to open one', () {
      // The security half is the rule; this is the half that stops a
      // permission error being offered to a buyer as a button.
      final timeline =
          File('lib/presentation/widgets/service_timeline.dart').readAsStringSync();
      expect(timeline, contains('record.hasReceipt && onOpenReceipt != null'));

      final buyerCard = File('lib/presentation/widgets/documented_history_card.dart')
          .readAsStringSync();
      expect(buyerCard.contains('onOpenReceipt'), isFalse,
          reason: "the buyer's copy must not pass the callback");
    });
  });

  group('SEC-06 — a listing cannot claim what its passport does not hold', () {
    final cars = slice('match /cars/{carId} {', 'match /private/{docId}');

    test('the documentation claim is checked against the vehicle', () {
      expect(rules, contains('function claimsMatchThePassport'));
      expect(rules, contains('function documentedByRecord'));
      expect(cars, contains('claimsMatchThePassport(request.resource.data)'));
    });

    test('and the same threshold the app uses — three records, six months', () {
      final fn = slice('function documentedByRecord', '}');
      expect(fn, contains("serviceCount', 0) >= 3"));
      // 180 days in milliseconds; the app counts months as days ~/ 30.
      expect(fn, contains('15552000000'));
    });

    test('a listing with no passport may not claim one', () {
      final fn = slice('function claimsMatchThePassport', 'function claimsUnchanged');
      expect(fn, contains("!('vehicleId' in d)"));
      expect(fn, contains("hasDocumentedHistory', false) == false"));
    });

    test('a listing cannot be handed to another account', () {
      expect(cars, contains(
          'request.resource.data.sellerId == resource.data.sellerId'));
    });

    test('nor its age reset — retention counts from it', () {
      expect(cars, contains(
          'request.resource.data.createdAt == resource.data.createdAt'));
    });

    test("the registry's answer changes only beside a server-clock date", () {
      // It was frozen outright until 10/2026, which killed the seller's
      // refresh (SEC-21). Replacing it is allowed; rewriting it under the old
      // date, or moving the date alone, is not — executed in
      // test/rules/receipt_and_registry.mjs.
      expect(cars, contains(".hasAny(['govSnapshot', 'govCheckedAt'])"));
      expect(cars, contains('request.resource.data.govCheckedAt == request.time'));
      final repo =
          File('lib/data/repositories/car_repository.dart').readAsStringSync();
      expect(repo, contains("'govCheckedAt': FieldValue.serverTimestamp()"));
    });

    test('and a refusal of our own is not blamed on the registry', () {
      final card = File('lib/presentation/widgets/registry_refresh_card.dart')
          .readAsStringSync();
      final ours = card.indexOf('on FirebaseException catch');
      final theirs = card.indexOf('לא הצלחנו להגיע למרשם');
      expect(ours, greaterThan(-1));
      expect(theirs, greaterThan(ours),
          reason: 'the Firestore refusal is caught before the generic branch');
    });

    test('what is still open is written down, not implied', () {
      // A rule cannot call data.gov.il, so a forged snapshot at create time
      // survives this fix. The comment says so where the next reader will be.
      expect(rules, contains('a rule cannot call'));
    });
  });

  group('SEC-12 — a message has a ceiling', () {
    final messages = slice('match /messages/{messageId} {', '}');

    test('two thousand characters, checked in the rules', () {
      expect(messages, contains("get('text', '').size() <= 2000"));
    });

    test('and the conversation stays append-only', () {
      expect(messages.contains('allow update'), isFalse);
      expect(messages.contains('allow delete'), isFalse);
    });
  });

  test('SEC-16 — the release is signed v2 + v3, and not v1', () {
    // Raising minSdk to 24 was supposed to turn v3 on by itself. It did not:
    // the published 0.9.13 came back `v3 scheme: false` from
    // `apksigner verify --verbose`, so the schemes are named explicitly. The
    // lesson is the general one — verify the artefact, not the documentation.
    //
    // v1 is JAR signing, what CVE-2017-13156 attacks, and it matters for a
    // sideloaded APK; nothing below Android 7 can install this build anyway.
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('minSdk = 24'));
    expect(gradle, contains('enableV3Signing = true'));
    expect(gradle, contains('enableV2Signing = true'));
    expect(gradle, contains('enableV1Signing = false'));
  });

  // The badge counters on the passport. The rules behaviour itself is
  // executed in test/rules/service_count_honest.mjs; this pins the two halves
  // that must agree, because a client that stops naming its record is locked
  // out of logging services, and a rule that stops checking it is SEC-06 with
  // the door open again.
  group('the service count rises only with the record that earns it', () {
    final vehicles = slice('match /vehicles/{vehicleId} {', 'match /services/');
    final repo =
        File('lib/data/repositories/service_repository.dart').readAsStringSync();

    test('every vehicle update goes through the check', () {
      expect(vehicles, contains('&& serviceCountedHonestly()'));
    });

    test('the increment needs a record that is new in this very write', () {
      final fn = slice('function serviceCountedHonestly', 'allow create');
      expect(fn, contains('!exists('));
      expect(fn, contains('existsAfter('));
      expect(fn, contains('before.serviceCount + 1'));
    });

    test('while the count holds, the dates cannot move', () {
      final fn = slice('function serviceCountedHonestly', 'allow create');
      expect(fn, contains(".hasAny(['firstServiceAt', 'lastServiceAt', 'lastServiceId'])"));
    });

    test('a passport is born with no dates', () {
      expect(vehicles, contains("get('firstServiceAt', null) == null"));
      expect(vehicles, contains("get('lastServiceAt', null) == null"));
    });

    test('addService names the record it is counting', () {
      expect(repo, contains("'lastServiceId': serviceRef.id"));
      // Rewriting an unchanged lastServiceAt would round-trip it through a
      // DateTime and fail the rule's exact comparison.
      expect(repo, contains("if (advancesLast) 'lastServiceAt': record.date"));
    });
  });
}
