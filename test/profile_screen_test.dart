import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/constants/app_config.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/models/user_model.dart';
import 'package:bonnetcheck/data/repositories/account_deletion_repository.dart';
import 'package:bonnetcheck/data/repositories/auth_repository.dart';
import 'package:bonnetcheck/data/repositories/operator_inbox_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/operator_inbox_provider.dart';
import 'package:bonnetcheck/presentation/screens/shared/profile_screen.dart';

/// The profile as a signed-in person sees it (12/2026). Until now only the
/// guest's version was ever built by a test.
class _User extends Fake implements User {
  _User({this.email, this.displayName, this.emailVerified = false});
  @override
  String get uid => 'me';
  @override
  final String? email;
  @override
  final String? displayName;
  @override
  final bool emailVerified;
}

class _Auth extends Fake implements AuthRepository {
  _Auth(this.user, this.model);
  User? user;
  UserModel? model;
  bool refuse = false;
  int signOuts = 0;
  final _changes = StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() async* {
    yield user;
    yield* _changes.stream;
  }

  @override
  Future<UserModel?> fetchCurrentUserModel() async =>
      user == null ? null : model;

  @override
  Future<void> updateName(String name) async {
    if (refuse) throw StateError('refused');
    model = model!.copyWith(name: name);
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    user = null;
    _changes.add(null);
  }
}

class _Firebase extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => _User();
}

class _Deletion extends Fake implements AccountDeletionRepository {
  _Deletion(this.run);
  Future<void> Function() run;
  int calls = 0;
  @override
  Future<void> deleteEverything() {
    calls++;
    return run();
  }
}

UserModel account({String name = 'דנה לוי', String phone = '+972501234567'}) =>
    UserModel(
      uid: 'me',
      name: name,
      phone: phone,
      role: UserRole.seller,
      verified: true,
      rating: 0,
      createdAt: DateTime(2026),
    );

CarModel car(String id) => CarModel(
      id: id,
      plate: '',
      make: 'מאזדה',
      model: 'CX-5',
      year: 2019,
      price: 98000,
      km: 92000,
      hand: 2,
      area: 'חיפה',
      sellerId: 'me',
      status: CarStatus.active,
      photos: const [],
      reasonForSelling: '',
      createdAt: DateTime.now(),
    );

void main() {
  Future<void> open(WidgetTester t, _Auth auth,
      {CarModel? listing,
      List<CarModel> saved = const [],
      _Deletion? deletion,
      double width = 390,
      double height = 1300,
      double scale = 1}) async {
    t.view.physicalSize = Size(width * 2, height * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final router = GoRouter(initialLocation: '/profile', routes: [
      GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
      GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(body: Text('LOGIN'))),
    ]);
    await t.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        myActiveListingProvider.overrideWithValue(AsyncData(listing)),
        savedCarsProvider.overrideWith((ref) => Stream.value(saved)),
        operatorInboxRepositoryProvider.overrideWithValue(
            OperatorInboxRepository(FakeFirebaseFirestore())),
        if (deletion != null)
          accountDeletionRepositoryProvider.overrideWithValue(deletion),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child:
              Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('it says which account this is, and nothing about the person',
      (t) async {
    await open(t, _Auth(_User(), account()));
    expect(find.text('דנה לוי'), findsOneWidget);
    expect(find.text('050-123-4567'), findsOneWidget,
        reason: 'a seller who had published saw a badge instead');
    expect(find.textContaining('הושלמה'), findsNothing);
  });

  testWidgets('a Google account shows its own name and address', (t) async {
    await open(
        t,
        _Auth(_User(email: 'dana@example.com', displayName: 'Dana Levi'),
            account(name: '', phone: '')));
    expect(find.text('Dana Levi'), findsOneWidget);
    expect(find.text('dana@example.com'), findsOneWidget);
  });

  test('a number is written the way people here write it', () {
    expect(localPhone('+972501234567'), '050-123-4567');
    expect(localPhone('+14155550100'), '+14155550100');
    expect(localPhone(''), '');
  });

  testWidgets('the name can be changed', (t) async {
    final auth = _Auth(_User(), account());
    await open(t, auth);
    await t.tap(find.text('עריכה'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), ' דנה כהן ');
    await t.pump();
    await t.tap(find.text('שמירה'));
    await t.pumpAndSettle();
    expect(auth.model!.name, 'דנה כהן');
    expect(find.text('דנה כהן'), findsOneWidget);
  });

  testWidgets('a name that was not saved says so and stays open', (t) async {
    final auth = _Auth(_User(), account())..refuse = true;
    await open(t, auth);
    await t.tap(find.text('עריכה'));
    await t.pumpAndSettle();
    await t.tap(find.text('שמירה'));
    await t.pumpAndSettle();
    expect(find.text('השם לא נשמר. נסו שוב.'), findsOneWidget);
  });

  test('changing the name leaves the rest of the account alone', () async {
    // Publishing is decided on the other fields.
    final db = FakeFirebaseFirestore();
    await db.doc('users/me').set(account().toFirestore());
    await AuthRepository(auth: _Firebase(), firestore: db).updateName('דנה כהן');
    final after = (await db.doc('users/me').get()).data()!;
    expect(after['name'], 'דנה כהן');
    expect(after['phone'], '+972501234567');
    expect(after['verified'], isTrue);
    expect(after['role'], 'seller');
  });

  testWidgets('the rows say what is behind them', (t) async {
    await open(t, _Auth(_User(), account()),
        listing: car('a'), saved: [car('b')]);
    expect(find.text('מאזדה CX-5\u200F · 98,000 ₪'), findsOneWidget);
    expect(find.text('רכב אחד'), findsOneWidget);
    expect(find.text('פרסום מודעה'), findsNothing,
        reason: 'there is already a listing up');
  });

  testWidgets('with nothing for sale, publishing is one tap away', (t) async {
    await open(t, _Auth(_User(), account()), saved: [car('b'), car('c')]);
    expect(find.text('פרסום מודעה'), findsOneWidget);
    expect(find.text('2 רכבים'), findsOneWidget);
  });

  testWidgets('the operator sees the requests while signed in', (t) async {
    // The card was on the guest screen only, where nobody is an operator.
    await open(
        t,
        _Auth(_User(email: AppConfig.operatorEmail, emailVerified: true),
            account()));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('פניות ממתינות'), findsOneWidget);
  });

  testWidgets('and nobody else does', (t) async {
    await open(t, _Auth(_User(email: 'x@y.z', emailVerified: true), account()));
    expect(find.textContaining('פניות ממתינות'), findsNothing);
  });

  testWidgets('signing out asks, then goes to the sign-in page', (t) async {
    final auth = _Auth(_User(), account());
    await open(t, auth);
    await t.tap(find.text('התנתקות'));
    await t.pumpAndSettle();
    await t.tap(find.text('ביטול'));
    await t.pumpAndSettle();
    expect(auth.signOuts, 0);
    await t.tap(find.text('התנתקות'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'התנתקות'));
    await t.pumpAndSettle();
    expect(auth.signOuts, 1);
    expect(find.text('LOGIN'), findsOneWidget);
  });

  group('deleting the account', () {
    Future<void> ask(WidgetTester t) async {
      await t.tap(find.text('מחיקת החשבון והמידע שלי'));
      await t.pumpAndSettle();
    }

    testWidgets('it lists what goes, as the privacy policy does', (t) async {
      await open(t, _Auth(_User(), account()),
          deletion: _Deletion(() async {}));
      await ask(t);
      // Notes and reports have been deleted too since 10/2026; the dialog
      // went on saying they stay.
      expect(find.textContaining('• הערות, ביקורות ודיווחים שכתבתם'),
          findsOneWidget);
      expect(find.textContaining('מה שנשאר: שיחות'), findsOneWidget);
    });

    testWidgets('it runs once, in view, and cannot be dismissed', (t) async {
      final done = Completer<void>();
      final auth = _Auth(_User(), account());
      final deletion = _Deletion(() => done.future);
      await open(t, auth, deletion: deletion);
      await ask(t);
      await t.tap(find.text('מחקו את החשבון'));
      await t.pump();
      expect(find.textContaining('מוחקים'), findsOneWidget);
      await t.tapAt(const Offset(5, 5));
      await t.binding.handlePopRoute();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('מוחקים'), findsOneWidget);
      // The account going away rebuilds the page behind as a guest's.
      await auth.signOut();
      await t.pump();
      done.complete();
      await t.pumpAndSettle();
      expect(deletion.calls, 1);
      expect(find.text('LOGIN'), findsOneWidget);
    });

    testWidgets('a failure offers another try', (t) async {
      final deletion = _Deletion(() async => throw StateError('offline'));
      await open(t, _Auth(_User(), account()), deletion: deletion);
      await ask(t);
      await t.tap(find.text('מחקו את החשבון'));
      await t.pumpAndSettle();
      expect(find.textContaining('המחיקה לא הושלמה'), findsOneWidget);
      deletion.run = () async {};
      await t.tap(find.text('נסו שוב'));
      await t.pumpAndSettle();
      expect(find.text('LOGIN'), findsOneWidget);
    });

    testWidgets('an old sign-in leaves the last step on screen', (t) async {
      final auth = _Auth(_User(), account());
      await open(t, auth,
          deletion:
              _Deletion(() async => throw AccountDeletionNeedsRecentLogin()));
      await ask(t);
      await t.tap(find.text('מחקו את החשבון'));
      await t.pumpAndSettle();
      expect(find.textContaining('נשאר צעד אחד'), findsOneWidget);
      await t.tap(find.text('התחברות מחדש'));
      await t.pumpAndSettle();
      expect(auth.signOuts, 1);
      expect(find.text('LOGIN'), findsOneWidget);
    });
  });

  testWidgets('it fits a narrow phone at large text, dialogs included',
      (t) async {
    await open(t, _Auth(_User(), account(name: 'אלכסנדרה־מרגלית בן־שושן')),
        listing: car('a'), width: 320, height: 2400, scale: 1.5);
    expect(t.takeException(), isNull);
    await t.tap(find.text('מחיקת החשבון והמידע שלי'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('a guest can write to us', (t) async {
    await open(t, _Auth(null, null));
    expect(find.text('צרו קשר'), findsOneWidget);
  });
}
