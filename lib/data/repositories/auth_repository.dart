import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import '../models/user_model.dart';

/// Wraps all Firebase Auth (phone OTP) + the users/{uid} Firestore document.
/// UI never touches FirebaseAuth or Firestore directly — only this class.
class AuthRepository {
  AuthRepository({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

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
  /// Throws [AccountHasBeenErased] when this uid has an erasure tombstone.
  /// Creating the profile again is refused by the rules, and it has to be:
  /// the profile's absence is half of what grants the erasure exception, and
  /// for seven weeks this method handed that exception back for free to any
  /// account that had deleted its own profile document. The full account is in
  /// the `isErasingAccount()` comment in `firestore.rules`.
  ///
  /// The caller signs the person out. A new sign-in is a new uid, which is
  /// the point: leaving is one-way for the uid, not for the person.
  Future<UserModel> _ensureUserDoc({
    required String uid,
    required String phone,
  }) async {
    final ref = _users.doc(uid);
    final snap = await ref.get();

    if (snap.exists && snap.data() != null) {
      return UserModel.fromFirestore(snap.data()!, uid);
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
    try {
      await ref.set(fresh.toFirestore());
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        await _auth.signOut();
        throw AccountHasBeenErased();
      }
      rethrow;
    }
    return fresh;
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

/// This account was deleted, and the uid cannot be used again.
///
/// Firestore refuses to re-create the profile for a uid that carries an
/// erasure tombstone, which is what makes leaving one-way. The user has
/// already been signed out by the time this is thrown; signing in again
/// issues a new uid and a clean profile.
class AccountHasBeenErased implements Exception {}
