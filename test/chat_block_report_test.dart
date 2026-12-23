import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/repositories/chat_repository.dart';
import 'package:bonnetcheck/data/repositories/operator_inbox_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/chat_provider.dart';
import 'package:bonnetcheck/presentation/providers/operator_inbox_provider.dart';
import 'package:bonnetcheck/presentation/screens/shared/chat_list_screen.dart';
import 'package:bonnetcheck/presentation/screens/shared/chat_screen.dart';
import 'package:bonnetcheck/presentation/widgets/chat_safety.dart';
import 'package:bonnetcheck/presentation/widgets/login_required_sheet.dart';

/// Blocking and reporting in the chat, on a fake database. That the rules
/// refuse what a block refuses is executed in test/rules/chat_block_report.mjs.
class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
}

void main() {
  late FakeFirebaseFirestore db;
  final now = DateTime.now();

  setUp(() => db = FakeFirebaseFirestore());

  Future<void> chat(String id, String seller, String title,
          {Map<String, Object?> extra = const {}}) =>
      db.doc('chats/$id').set({
        'participants': ['buyer', seller],
        'buyerId': 'buyer',
        'sellerId': seller,
        'carId': 'car1',
        'carTitle': title,
        'carPhoto': '',
        'lastMessage': 'שלום',
        'lastMessageAt': now,
        'lastSenderId': seller,
        'createdAt': now,
        ...extra,
      });

  Future<ProviderContainer> open(WidgetTester t, String path,
      {Object? refuse,
      double width = 390,
      double height = 800,
      double scale = 1}) async {
    t.view.physicalSize = Size(width * 2, height * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final router = GoRouter(initialLocation: path, routes: [
      GoRoute(path: '/chats', builder: (_, __) => const ChatListScreen()),
      GoRoute(
          path: '/chat/:id',
          builder: (_, s) => ChatScreen(chatId: s.pathParameters['id']!)),
    ]);
    await t.pumpWidget(ProviderScope(
      overrides: [
        chatRepositoryProvider.overrideWithValue(ChatRepository(firestore: db)),
        authStateProvider.overrideWith((ref) => Stream.value(_User('buyer'))),
        carByIdProvider.overrideWith((ref, id) async => null),
        if (refuse != null)
          sendMessageProvider
              .overrideWithValue((_, __) async => throw refuse),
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
    await t.pumpAndSettle();
    return ProviderScope.containerOf(t.element(find.byType(Scaffold).first));
  }

  Future<void> menu(WidgetTester t, String item) async {
    await t.tap(find.byTooltip('דיווח וחסימה'));
    await t.pumpAndSettle();
    await t.tap(find.text(item));
    await t.pumpAndSettle();
  }

  Future<bool> blockedInDb(String uid) async =>
      (await db.doc('users/buyer/blocked/$uid').get()).exists;

  testWidgets('blocking asks first, closes the field, and can be undone',
      (t) async {
    await chat('c1', 'seller', 'מאזדה CX-5');
    await open(t, '/chat/c1');

    await menu(t, 'חסימת הצד השני');
    expect(find.textContaining('גם לא על רכב אחר'), findsOneWidget);
    await t.tap(find.text('ביטול'));
    await t.pumpAndSettle();
    expect(await blockedInDb('seller'), isFalse);
    expect(find.byType(TextField), findsOneWidget);

    await menu(t, 'חסימת הצד השני');
    await t.tap(find.text('חסימה'));
    await t.pumpAndSettle();
    expect(await blockedInDb('seller'), isTrue);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(BlockedBar), findsOneWidget);

    await t.tap(find.descendant(
        of: find.byType(BlockedBar), matching: find.text('ביטול החסימה')));
    await t.pumpAndSettle();
    expect(await blockedInDb('seller'), isFalse);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a block keeps the car and never a name', (t) async {
    await chat('c1', 'seller', 'מאזדה CX-5');
    await open(t, '/chat/c1');
    await menu(t, 'חסימת הצד השני');
    await t.tap(find.text('חסימה'));
    await t.pumpAndSettle();
    final d = (await db.doc('users/buyer/blocked/seller').get()).data()!;
    expect(d.keys, unorderedEquals(['chatId', 'carTitle', 'createdAt']));
  });

  testWidgets('an empty blocked conversation suggests nothing to send',
      (t) async {
    await chat('c1', 'seller', 'מאזדה CX-5');
    await db.doc('users/buyer/blocked/seller').set({'chatId': 'c1'});
    await open(t, '/chat/c1');
    expect(find.text('עוד לא נשלחה הודעה'), findsOneWidget);
    expect(find.text('היי, הרכב עדיין זמין?'), findsNothing);
  });

  testWidgets('every chat with a blocked person leaves the list and the badge',
      (t) async {
    await chat('c1', 'seller', 'מאזדה CX-5');
    await chat('c2', 'seller', 'קיה ספורטאז׳');
    await chat('c3', 'another', 'טויוטה קורולה');
    // The chat they were blocked from was hidden too: the block must still
    // have somewhere to be undone.
    await db.doc('chats/c1').update({
      'hiddenAt': {'buyer': now.add(const Duration(minutes: 1))},
    });
    await db
        .doc('users/buyer/blocked/seller')
        .set({'chatId': 'c1', 'carTitle': 'מאזדה CX-5'});
    final c = await open(t, '/chats');

    expect(find.text('טויוטה קורולה'), findsOneWidget);
    expect(find.text('קיה ספורטאז׳'), findsNothing);
    expect(c.read(unreadCountProvider), 1);

    await t.tap(find.text('חסומים (1)'));
    await t.pumpAndSettle();
    expect(find.text('מאזדה CX-5'), findsOneWidget);
    await t.tap(find.text('ביטול החסימה'));
    await t.pumpAndSettle();
    expect(find.text('קיה ספורטאז׳'), findsOneWidget);
    expect(find.textContaining('חסומים'), findsNothing);
  });

  testWidgets('a report keeps the reason and no messages, and can block too',
      (t) async {
    await chat('c1', 'seller', 'מאזדה CX-5');
    await db.collection('chats/c1/messages').add(
        {'senderId': 'seller', 'text': 'הודעה פרטית', 'createdAt': now});
    await open(t, '/chat/c1', height: 1200);
    await menu(t, 'דיווח על השיחה');
    expect(find.textContaining('ההודעות עצמן לא'), findsOneWidget);
    await t.tap(find.text('חשד להונאה'));
    await t.enterText(find.byType(TextField).last, 'ביקש מקדמה');
    await t.tap(find.text('לחסום גם'));
    await t.pump();
    await t.tap(find.text('שלחו דיווח'));
    await t.pumpAndSettle();

    final d = (await db.doc('chat_reports/c1__seller__buyer').get()).data()!;
    expect(d['note'], 'חשד להונאה — ביקש מקדמה');
    expect(d['reportedUid'], 'seller');
    expect(d.containsKey('handledAt'), isTrue);
    expect(d.toString(), isNot(contains('הודעה פרטית')));
    expect(await blockedInDb('seller'), isTrue);
    expect(find.textContaining('הדיווח נשלח'), findsOneWidget);
  });

  testWidgets('a second report while the first waits says so', (t) async {
    await chat('c1', 'seller', 'מאזדה CX-5');
    await db.doc('chat_reports/c1__seller__buyer').set({'handledAt': null});
    await open(t, '/chat/c1', height: 1200);
    await menu(t, 'דיווח על השיחה');
    await t.tap(find.text('סיבה אחרת'));
    await t.pump();
    await t.tap(find.text('שלחו דיווח'));
    await t.pumpAndSettle();
    expect(find.textContaining('כבר דיווחתם'), findsOneWidget);
    expect(await blockedInDb('seller'), isFalse);
  });

  testWidgets('a refused message is told apart from a failed one', (t) async {
    await chat('c1', 'seller', 'מאזדה CX-5');
    await open(t, '/chat/c1',
        refuse: FirebaseException(
            plugin: 'cloud_firestore', code: 'permission-denied'));
    await t.enterText(find.byType(TextField), 'היי');
    await t.pump();
    await t.tap(find.byIcon(Icons.send_rounded));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('אי אפשר לשלוח הודעות בשיחה הזו.'), findsOneWidget);
    expect(find.textContaining('חסמ'), findsNothing,
        reason: 'being blocked is not announced');
  });

  testWidgets('the report form fits a short narrow phone at large text',
      (t) async {
    await chat('c1', 'seller', 'מאזדה CX-5');
    await db
        .doc('users/buyer/blocked/x')
        .set({'chatId': 'c9', 'carTitle': 'שם ארוך מאוד של רכב ' * 5});
    await open(t, '/chat/c1', width: 320, height: 480, scale: 1.5);
    await menu(t, 'דיווח על השיחה');
    expect(t.takeException(), isNull);
    await open(t, '/chats', width: 320, height: 480, scale: 1.5);
    expect(t.takeException(), isNull);
  });

  test('a reason names what happened, never what somebody is', () {
    for (final r in chatReportReasons) {
      expect(r, isNot(matches(RegExp('נוכל|רמאי|מטריד|עבריין'))));
    }
  });

  group('the operator inbox', () {
    test('carries a chat report and the account it is about', () {
      final item = OperatorInboxRepository.openOnly(InboxKind.chatReport, {
        'r': {'reportedUid': 'seller', 'note': 'הטרדה או איומים'},
      }).single;
      expect(item.kind.collection, 'chat_reports');
      expect(item.reportedUid, 'seller');
    });

    test('stays live for every kind, not only the last one', () async {
      InboxItem item(String id, int day) => InboxItem(
          id: id,
          kind: InboxKind.correction,
          createdAt: DateTime(2026, 12, day));
      final a = StreamController<List<InboxItem>>();
      final b = StreamController<List<InboxItem>>();
      final seen = <String>[];
      final sub = mergeInbox([a.stream, b.stream])
          .listen((l) => seen.add(l.map((i) => i.id).join(',')));
      a.add([item('a', 2)]);
      await pumpEventQueue();
      expect(seen, isEmpty, reason: 'half an inbox is not an inbox');
      b.add([item('b', 1)]);
      await pumpEventQueue();
      a.add([]); // the first kind was handled
      await pumpEventQueue();
      expect(seen, ['b,a', 'b']);
      await sub.cancel();
      expect(a.hasListener || b.hasListener, isFalse);
    });
  });

  testWidgets('a guest is told how signing in really works', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => showLoginRequired(c, action: 'לשלוח הודעה'),
          child: const Text('x'),
        ),
      ),
    ));
    await t.tap(find.text('x'));
    await t.pumpAndSettle();
    expect(find.textContaining('Google'), findsOneWidget);
    expect(find.textContaining('SMS'), findsNothing,
        reason: 'phone sign-in is switched off');
  });
}
