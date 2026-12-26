import 'dart:io';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/user_model.dart';
import 'package:bonnetcheck/data/repositories/account_deletion_repository.dart';
import 'package:bonnetcheck/data/repositories/auth_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/screens/auth/login_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Leaving, when Firebase asks for a fresh sign-in half-way.
///
/// It refuses to delete a credential on an old sign-in, which is most of them,
/// so the ordinary deletion is two visits: the data goes, the person signs in
/// again, the credential goes. The tombstone that made leaving one-way turned
/// the second visit away, so the credential stayed for good and its owner
/// could never enter again.
class _User extends Fake implements User {
  _User(this.auth);
  final _Auth auth;
  @override
  String get uid => 'me';
  @override
  String? get phoneNumber => null;
  @override
  Future<void> delete() async {
    auth.deletes++;
    if (!auth.fresh) throw FirebaseAuthException(code: 'requires-recent-login');
    auth.credentialExists = false;
    auth.user = null;
  }
}

class _Result extends Fake implements UserCredential {
  _Result(this.user);
  @override
  final User? user;
}

/// One Google account. The uid is the same for as long as it exists.
class _Auth extends Fake implements FirebaseAuth {
  bool fresh = false;
  bool credentialExists = true;
  int deletes = 0;
  int signOuts = 0;
  late User? user = _User(this);

  @override
  User? get currentUser => user;
  @override
  Future<void> signOut() async {
    signOuts++;
    user = null;
  }

  @override
  Future<UserCredential> signInWithProvider(AuthProvider provider) async {
    fresh = true;
    credentialExists = true;
    return _Result(user = _User(this));
  }
}

class _Repo extends Fake implements AuthRepository {
  _Repo(this.error);
  final Object error;
  @override
  User? get currentUser => null;
  @override
  Stream<User?> authStateChanges() => Stream.value(null);
  @override
  Future<UserModel?> fetchCurrentUserModel() async => null;
  @override
  Future<UserModel> signInWithGoogle() async => throw error;
}

void main() {
  late FakeFirebaseFirestore db;
  late _Auth auth;
  late AccountDeletionRepository deletion;

  Future<bool> there(String path) async => (await db.doc(path).get()).exists;

  setUp(() async {
    db = FakeFirebaseFirestore();
    auth = _Auth();
    deletion = AccountDeletionRepository(
        auth: auth, firestore: db, sweepStorage: (_) async {});
    await db.doc('users/me').set({'name': 'דנה'});
    await db.doc('vehicles/v1').set({'ownerId': 'me'});
  });

  test('signing in again finishes the deletion, credential included',
      () async {
    await expectLater(deletion.deleteEverything(),
        throwsA(isA<AccountDeletionNeedsRecentLogin>()));
    expect(auth.credentialExists, isTrue);
    expect(await there('vehicles/v1'), isFalse);
    await auth.signOut();

    await expectLater(
        AuthRepository(auth: auth, firestore: db).signInWithGoogle(),
        throwsA(isA<AccountHasBeenErased>()));
    expect(auth.credentialExists, isFalse,
        reason: 'the account the person asked us to delete is still there');
    expect(auth.user, isNull);
    expect(await there('users/me'), isFalse,
        reason: 'the rules refuse a profile for a uid that has left');
  });

  test('what an interrupted deletion left behind goes too', () async {
    // Stopped after the profile: the tombstone is down, a vehicle remains.
    await db.doc('erasures/me').set({'at': DateTime(2026)});
    await db.doc('users/me').delete();
    await expectLater(
        AuthRepository(auth: auth, firestore: db).signInWithGoogle(),
        throwsA(isA<AccountHasBeenErased>()));
    expect(await there('vehicles/v1'), isFalse);
    expect(auth.credentialExists, isFalse);
  });

  test('a deletion that still cannot finish leaves the next try open',
      () async {
    await db.doc('erasures/me').set({'at': DateTime(2026)});
    await db.doc('users/me').delete();
    final offline = AuthRepository(
        auth: auth,
        firestore: db,
        finishErasure: () async => throw StateError('offline'));
    await expectLater(
        offline.signInWithGoogle(), throwsA(isA<AccountErasureUnfinished>()));
    expect(auth.user, isNull);
    expect(auth.credentialExists, isTrue);
    await expectLater(
        AuthRepository(auth: auth, firestore: db).signInWithGoogle(),
        throwsA(isA<AccountHasBeenErased>()));
    expect(auth.credentialExists, isFalse);
  });

  test('nobody else is deleted by signing in', () async {
    final repo = AuthRepository(auth: auth, firestore: db);
    expect((await repo.signInWithGoogle()).name, 'דנה');
    // A first sign-in: no profile, and no tombstone either.
    await db.doc('users/me').delete();
    expect((await repo.signInWithGoogle()).uid, 'me');
    expect(await there('users/me'), isTrue);
    expect(await there('vehicles/v1'), isTrue);
    expect(auth.deletes, 0);
  });

  test('a tombstone beside a living profile deletes nothing', () async {
    // The deletion stopped before the profile, so the account still stands.
    await db.doc('erasures/me').set({'at': DateTime(2026)});
    final repo = AuthRepository(auth: auth, firestore: db);
    expect((await repo.signInWithGoogle()).name, 'דנה');
    expect(auth.deletes, 0);
    expect(await there('vehicles/v1'), isTrue);
  });

  for (final (error, said) in [
    (AccountHasBeenErased(), 'המחיקה הושלמה'),
    (AccountErasureUnfinished(), 'עוד לא הסתיימה'),
    (StateError('x'), 'ההתחברות נכשלה. נסו שוב.'),
  ]) {
    testWidgets('the sign-in screen says: $said', (t) async {
      t.view.physicalSize = const Size(780, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(_Repo(error))],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Directionality(
              textDirection: TextDirection.rtl, child: LoginScreen()),
        ),
      ));
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.text('המשיכו עם Google'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.textContaining(said), findsOneWidget);
    });
  }

  test('the last step asks for a sign-in and nothing more', () {
    final profile = File('lib/presentation/screens/shared/profile_screen.dart')
        .readAsStringSync();
    expect(profile, contains('בלי ללחוץ שוב על מחיקה'));
  });
}
