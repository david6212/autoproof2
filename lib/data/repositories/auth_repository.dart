import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import '../models/user_model.dart';
import 'account_deletion_repository.dart';

/// Wraps all Firebase Auth (phone OTP) + the users/{uid} Firestore document.
/// UI never touches FirebaseAuth or Firestore directly — only this class.
class AuthRepository {
  AuthRepository({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    Future<void> Function()? finishErasure,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _finishErasure = finishErasure;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  /// Completes a deletion that stopped before its last step. Injected so a
  /// test can make it fail; by default it is the deletion itself.
  final Future<void> Function()? _finishErasure;

  /// Emits the current signed-in user (or null) whenever auth state changes.
  Stream<User?> authStateChanges() => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  /// Step 1 of phone auth: send an SMS code.
  ///
  /// On success, [onCodeSent] fires with a verificationId to use in
  /// [verifyOtp]. On Android auto-retrieval, [onAutoVerified] may fire with a
  /// ready credential instead. [onFailed] fires with a Hebrew error message.
  Future<void> sendOtp({
    required String phoneE164,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(String message) onFailed,
    void Function(PhoneAuthCredential credential)? onAutoVerified,
    int? resendToken,
  }) async {
    await _auth.verifyPhoneNumber(
      phoneNumber: phoneE164,
      forceResendingToken: resendToken,
      timeout: const Duration(seconds: 60),
      verificationCompleted: (credential) {
        onAutoVerified?.call(credential);
      },
      verificationFailed: (e) {
        onFailed(_mapAuthError(e));
      },
      codeSent: (verificationId, token) {
        onCodeSent(verificationId, token);
      },
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  /// Step 2 of phone auth: confirm the SMS code and sign in.
  /// Ensures a users/{uid} document exists, then returns the UserModel.
  Future<UserModel> verifyOtp({
    required String verificationId,
    required String smsCode,
  }) async {
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    return signInWithCredential(credential);
  }

  /// Sign in with a ready credential (used by both manual and auto flows).
  Future<UserModel> signInWithCredential(
      PhoneAuthCredential credential) async {
    final result = await _auth.signInWithCredential(credential);
    final user = result.user!;
    return _ensureUserDoc(uid: user.uid, phone: user.phoneNumber ?? '');
  }

  /// Attaches a phone number to the CURRENT account (used when someone signed
  /// in with Google or Apple and has no number on file). Publishing a listing
  /// requires one, so that a throwaway account can't post anonymously.
  ///
  /// If the number is already attached to a different account, Firebase throws
  /// `credential-already-in-use`, which surfaces as a Hebrew message.
  Future<void> linkPhone({
    required String verificationId,
    required String smsCode,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('לא מחובר');
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    try {
      await user.linkWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      throw Exception(_mapAuthError(e));
    }
    await user.reload();
    await _firestore
        .collection('users')
        .doc(user.uid)
        .set({'phone': _auth.currentUser?.phoneNumber ?? ''},
            SetOptions(merge: true));
  }

  /// Sign in with Google (popup on web, native federated flow on mobile).
  /// Requires the Google provider to be enabled in the Firebase console.
  Future<UserModel> signInWithGoogle() async {
    final provider = GoogleAuthProvider();
    final result = kIsWeb
        ? await _auth.signInWithPopup(provider)
        : await _auth.signInWithProvider(provider);
    final user = result.user!;
    return _ensureUserDoc(uid: user.uid, phone: user.phoneNumber ?? '');
  }

  /// Sign in with Apple. Requires an Apple Developer account + the Apple
  /// provider configured in Firebase before it will work.
  Future<UserModel> signInWithApple() async {
    final provider = OAuthProvider('apple.com')
      ..addScope('email')
      ..addScope('name');
    final result = kIsWeb
        ? await _auth.signInWithPopup(provider)
        : await _auth.signInWithProvider(provider);
    final user = result.user!;
    return _ensureUserDoc(uid: user.uid, phone: user.phoneNumber ?? '');
  }

  /// Reads users/{uid}; creates a fresh buyer document if none exists.
  ///
  /// A uid with an erasure tombstone and no profile is somebody in the middle
  /// of leaving, and the rules rightly refuse to write its profile back. The
  /// ordinary way to get here is not an attack: Firebase will not delete a
  /// credential on an old sign-in, so the person is asked to sign in again,
  /// and this is that sign-in.
  ///
  /// So the deletion is finished here, while the sign-in is fresh, and
  /// [AccountHasBeenErased] says it is done. Signing them out instead left the
  /// credential undeleted for good, and with it a Google account that could
  /// never enter again: the same credential is the same uid.
  Future<UserModel> _ensureUserDoc({
    required String uid,
    required String phone,
  }) async {
    final ref = _users.doc(uid);
    final snap = await ref.get();

    if (snap.exists && snap.data() != null) {
      return UserModel.fromFirestore(snap.data()!, uid);
    }

    if (await _isLeaving(uid)) {
      await _finishLeaving();
      throw AccountHasBeenErased();
    }

    final fresh = UserModel(
      uid: uid,
      name: '',
      phone: phone,
      role: UserRole.buyer,
      verified: false,
      rating: 0.0,
      createdAt: DateTime.now(),
    );
    await ref.set(fresh.toFirestore());
    return fresh;
  }

  Future<bool> _isLeaving(String uid) async =>
      (await _firestore.collection('erasures').doc(uid).get()).exists;

  /// The whole sweep again and not only the credential: it stopped somewhere,
  /// and what it already deleted costs nothing to look for twice.
  Future<void> _finishLeaving() async {
    try {
      await (_finishErasure ??
          AccountDeletionRepository(auth: _auth, firestore: _firestore)
              .deleteEverything)();
    } catch (_) {
      // Out, so that the next sign-in is fresh and tries again.
      await _auth.signOut();
      throw AccountErasureUnfinished();
    }
    // The credential is gone; this clears what the device still holds of it.
    await _auth.signOut();
  }

  /// Fetch the current user's Firestore document, or null if not signed in.
  Future<UserModel?> fetchCurrentUserModel() async {
    final u = _auth.currentUser;
    if (u == null) return null;
    final snap = await _users.doc(u.uid).get();
    if (!snap.exists || snap.data() == null) return null;
    return UserModel.fromFirestore(snap.data()!, u.uid);
  }

  /// Marks the current user as a verified private seller and saves their name.
  /// Throws if no user is signed in.
  Future<void> markVerifiedSeller({required String name}) async {
    final u = _auth.currentUser;
    if (u == null) {
      throw StateError('לא ניתן לאמת ללא התחברות.');
    }
    await _users.doc(u.uid).set(
      {
        'name': name,
        'role': UserRole.seller.name,
        'verified': true,
      },
      SetOptions(merge: true),
    );
  }

  /// Changes the name on the account, and nothing else on it.
  Future<void> updateName(String name) async {
    final u = _auth.currentUser;
    if (u == null) throw StateError('לא מחובר');
    await _users.doc(u.uid).set({'name': name}, SetOptions(merge: true));
  }

  Future<void> signOut() => _auth.signOut();

  /// A Firebase auth failure, in Hebrew, and never in a way that blames the
  /// reader for our own misconfiguration.
  ///
  /// The default used to be "האימות נכשל. נסו שוב." for everything. That is
  /// what David saw when phone verification broke, and it was worse than
  /// useless: the cause was that the release build's certificate had never
  /// been registered in Firebase, so no number and no amount of retrying
  /// could ever have worked. An error that says "try again" about something
  /// that cannot succeed sends a person in a circle.
  ///
  /// So the faults that are OURS say so, and anything unrecognised carries
  /// its code — a screenshot then names the problem instead of describing it.
  @visibleForTesting
  static String messageFor(String code) {
    switch (code) {
      // ---- the reader can fix these -----------------------------------
      case 'invalid-phone-number':
        return 'מספר הטלפון שגוי. בדקו ונסו שוב.';
      case 'invalid-verification-code':
        return 'הקוד שגוי. בדקו את הספרות ונסו שוב.';
      case 'session-expired':
      case 'code-expired':
        return 'הקוד פג תוקף. שלח קוד חדש.';
      case 'too-many-requests':
        return 'יותר מדי ניסיונות מהמספר הזה. נסו שוב בעוד כמה דקות.';
      case 'network-request-failed':
        return 'אין חיבור לרשת. בדקו את החיבור ונסו שוב.';

      // ---- the number is fine, the account is the problem --------------
      case 'credential-already-in-use':
      case 'account-exists-with-different-credential':
        return 'המספר הזה כבר משויך לחשבון אחר באפליקציה.';
      case 'provider-already-linked':
        return 'כבר יש מספר טלפון מאומת בחשבון הזה.';

      // ---- ours, and saying otherwise would be a lie --------------------
      case 'app-not-authorized':
      case 'missing-client-identifier':
      case 'invalid-app-credential':
        return 'הגרסה הזו של האפליקציה אינה מאושרת לאימות טלפון. זו תקלה '
            'בהגדרות שלנו ולא במספר שהזנתם — נתקן ונעדכן.';
      case 'operation-not-allowed':
        return 'אימות טלפון אינו פעיל כרגע בצד שלנו. זו תקלה שלנו.';
      case 'quota-exceeded':
        return 'מכסת ההודעות שלנו נגמרה להיום. זו תקלה שלנו, לא במספר שלכם.';

      // The one that was actually happening, unnamed until 25/08.
      //
      // Phone verification had been failing since 13/08 and the cause was
      // recorded as unknown, waiting for a user to report the code this
      // message prints in brackets. It was found instead by asking the
      // Identity Toolkit REST API directly, with the web key, for a number
      // that could not receive anything:
      //
      //   accounts:sendVerificationCode -> "BILLING_NOT_ENABLED"
      //
      // Firebase phone auth requires the Blaze plan. Not the keystore, not the
      // SHA-1 — both of those were checked and re-checked for weeks. The same
      // probe showed Israel IS an allowed SMS region, so nothing else is
      // misconfigured.
      case 'billing-not-enabled':
      case 'BILLING_NOT_ENABLED':
        return 'אימות ב-SMS אינו פעיל כרגע — תקלה בהגדרות שלנו, לא '
            'במספר שלכם. אפשר להתחבר עם חשבון Google במקום.';

      default:
        return 'האימות נכשל ($code). אם זה חוזר, שלחו לנו צילום מסך.';
    }
  }

  String _mapAuthError(FirebaseAuthException e) => messageFor(e.code);
}

/// A deletion this person had started is now complete, credential included.
///
/// They are signed out by the time this is thrown. Signing in once more opens
/// a new account, with a new uid.
class AccountHasBeenErased implements Exception {}

/// A deletion this person had started could not be finished just now.
///
/// They are signed out, and the next sign-in tries again.
class AccountErasureUnfinished implements Exception {}

/// What to tell somebody whose sign-in ended in one of the two above, or null
/// when it did not. "Try again" is wrong advice for the first of them.
String? leavingMessage(Object error) => switch (error) {
      AccountHasBeenErased() =>
        'המחיקה הושלמה והחשבון נמחק. כדי לפתוח חשבון חדש, התחברו שוב.',
      AccountErasureUnfinished() =>
        'מחיקת החשבון עוד לא הסתיימה. בדקו את החיבור לרשת והתחברו שוב '
            'כדי להשלים אותה.',
      _ => null,
    };
