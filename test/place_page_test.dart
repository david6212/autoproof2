import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/place.dart';
import 'package:bonnetcheck/data/models/place_review.dart';
import 'package:bonnetcheck/data/models/service_record.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/operator_inbox_provider.dart';
import 'package:bonnetcheck/presentation/providers/place_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/places/place_detail_screen.dart';

/// The garage / car wash page (12/2026): one main action, the details in
/// words, your own visits, and how the ratings are spread.
class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

Place place({
  String? phone = '04-8123456',
  String address = 'דרך יפו 12',
  double lat = 0,
  double lng = 0,
  int count = 0,
  int sum = 0,
}) => Place(
  id: 'p1',
  source: PlaceSource.community,
  category: PlaceCategory.garageMechanical,
  name: 'מוסך הכרמל',
  address: address,
  city: 'חיפה',
  phone: phone,
  lat: lat,
  lng: lng,
  ratingCount: count,
  ratingSum: sum,
  createdAt: DateTime(2026, 1, 1),
);

PlaceReview review(
  String uid,
  int rating, {
  String text = '',
  bool hidden = false,
}) => PlaceReview(
  uid: uid,
  rating: rating,
  text: text,
  serviceType: text.isEmpty ? '' : 'טיפול תקופתי',
  costPaid: text.isEmpty ? null : 850,
  authorName: 'דנה כ.',
  createdAt: DateTime(2026, 11, 3),
  hiddenByOperator: hidden,
);

ServiceRecord service(
  String id, {
  int cost = 0,
  String? corrects,
  String at = 'p1',
  int month = 5,
}) => ServiceRecord(
  id: id,
  type: ServiceType.routine,
  title: 'טיפול $id',
  date: DateTime(2026, month, 4),
  km: 60000,
  cost: cost,
  placeId: at,
  correctsServiceId: corrects,
  addedByOwnerId: 'me',
  createdAt: DateTime(2026, month, 4),
);

Future<void> open(
  WidgetTester t, {
  Place? at,
  List<PlaceReview> reviews = const [],
  PlaceReview? mine,
  List<ServiceRecord> services = const [],
  double width = 390,
  double scale = 1,
  double height = 1700,
  ThemeData? theme,
}) async {
  t.view.physicalSize = Size(width * 2, height * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final router = GoRouter(
    initialLocation: '/place/p1',
    routes: [
      GoRoute(
        path: '/place/:id',
        builder: (_, __) => const PlaceDetailScreen(placeId: 'p1'),
      ),
      GoRoute(
        path: '/place/:id/review',
        builder: (_, __) => const Scaffold(body: Text('REVIEW FORM')),
      ),
    ],
  );
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(_User())),
        placeByIdProvider('p1').overrideWith((ref) async => at ?? place()),
        placeReviewsProvider('p1').overrideWith((ref) => Stream.value(reviews)),
        myPlaceReviewProvider('p1').overrideWith((ref) async => mine),
        placeReportStateProvider(
          'p1',
        ).overrideWith((ref) async => (count: 0, mine: false)),
        myVehiclesProvider.overrideWith(
          (ref) => Stream.value([if (services.isNotEmpty) vehicle]),
        ),
        vehicleServicesProvider(
          vehicle.id,
        ).overrideWith((ref) => Stream.value(services)),
        isOperatorProvider.overrideWithValue(false),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        builder:
            (ctx, child) => MediaQuery(
              data: MediaQuery.of(
                ctx,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: child!,
              ),
            ),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}

final vehicle = Vehicle(
  id: 'v1',
  plate: '',
  ownerId: 'me',
  createdAt: DateTime(2026),
);

Finder filled(String label) =>
    find.ancestor(of: find.text(label), matching: find.bySubtype<FilledButton>());

void main() {
  group('one main action', () {
    testWidgets('the call, when there is a number', (t) async {
      await open(t);
      expect(filled('התקשרו'), findsOneWidget);
      expect(filled('נווטו'), findsNothing);
      expect(find.text('נווטו'), findsOneWidget);
    });

    testWidgets('the drive, when there is none, and it is said', (t) async {
      await open(t, at: place(phone: ' '));
      expect(find.text('התקשרו'), findsNothing);
      expect(filled('נווטו'), findsOneWidget);
      expect(find.text('לא נרשם מספר טלפון'), findsOneWidget);
    });
  });

  group('the details in words', () {
    testWidgets('address and number are readable, the number left to right', (
      t,
    ) async {
      await open(t);
      expect(find.text('דרך יפו 12, חיפה'), findsOneWidget);
      final number = t.widget<SelectableText>(find.byType(SelectableText));
      expect(number.data, '04-8123456');
      expect(number.textDirection, TextDirection.ltr);
    });

    testWidgets('a search by name is said to be one', (t) async {
      await open(t);
      expect(find.textContaining('יחפש לפי השם והכתובת'), findsOneWidget);
      await open(t, at: place(address: ''));
      expect(find.textContaining('יחפש לפי השם והעיר'), findsOneWidget);
      await open(t, at: place(lat: 32.8, lng: 35));
      expect(find.textContaining('הניווט יחפש'), findsNothing);
    });
  });

  group('your own visits', () {
    testWidgets('dates, amounts and their sum', (t) async {
      await open(
        t,
        services: [
          service('א', cost: 800),
          service('ב', cost: 1200, month: 9),
          service('ג', cost: 5000, at: 'other'),
        ],
      );
      expect(find.text('הייתם כאן 2 פעמים'), findsOneWidget);
      expect(find.text('800 ₪'), findsOneWidget);
      expect(find.text('2,000 ₪'), findsOneWidget);
      expect(find.text('טיפול ג'), findsNothing);
      expect(
        t.getTopLeft(find.text('טיפול ב')).dy,
        lessThan(t.getTopLeft(find.text('טיפול א')).dy),
      );
    });

    testWidgets('a corrected entry is one visit, not two', (t) async {
      await open(
        t,
        services: [
          service('א', cost: 800),
          service('ב', cost: 900, corrects: 'א', month: 6),
        ],
      );
      expect(find.text('הייתם כאן פעם אחת'), findsOneWidget);
      expect(find.text('800 ₪'), findsNothing);
      expect(find.text('סך הכול שרשמתם כאן'), findsNothing);
    });
  });

  group('reviews', () {
    testWidgets('none yet: said once, and the button opens the form', (
      t,
    ) async {
      await open(t);
      expect(find.textContaining('אין עדיין ביקורות'), findsOneWidget);
      expect(find.textContaining('נציג ממוצע'), findsNothing);
      await t.tap(find.text('כתבו ביקורת'));
      await t.pumpAndSettle();
      expect(find.text('REVIEW FORM'), findsOneWidget);
    });

    testWidgets('two reviews get no average and no spread', (t) async {
      await open(
        t,
        at: place(count: 2, sum: 10),
        reviews: [review('a', 5), review('b', 5)],
      );
      expect(find.text('5.0'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('נציג ממוצע מ-3 ביקורות ומעלה.'), findsOneWidget);
    });

    testWidgets('three get both, and a hidden one counts for nobody', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      await open(
        t,
        at: place(count: 3, sum: 12),
        reviews: [
          review('a', 5),
          review('b', 5),
          review('c', 2),
          review('d', 1, hidden: true),
        ],
      );
      expect(find.text('4.0'), findsOneWidget);
      expect(find.text('לפי 3 ביקורות'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(5));
      expect(find.bySemanticsLabel('2 ביקורות בדירוג 5 מתוך 5'), findsOneWidget);
      expect(find.bySemanticsLabel('ביקורת אחת בדירוג 2 מתוך 5'), findsOneWidget);
      expect(find.bySemanticsLabel('0 ביקורות בדירוג 1 מתוך 5'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('yours comes first and is edited where it stands', (t) async {
      final own = review('me', 4, text: 'שלי');
      await open(
        t,
        at: place(count: 2, sum: 9),
        reviews: [review('a', 5, text: 'אחר'), own],
        mine: own,
      );
      expect(find.text('כתבו ביקורת'), findsNothing);
      expect(
        t.getTopLeft(find.text('שלי')).dy,
        lessThan(t.getTopLeft(find.text('אחר')).dy),
      );
      await t.tap(find.text('ערכו את הביקורת'));
      await t.pumpAndSettle();
      expect(find.text('REVIEW FORM'), findsOneWidget);
    });
  });

  testWidgets('a narrow phone with large text does not overflow', (t) async {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await open(
        t,
        at: place(count: 3, sum: 12),
        reviews: [
          review('a', 5, text: 'שירות מהיר ומחיר הוגן'),
          review('b', 5),
          review('me', 2, text: 'חיכיתי הרבה'),
        ],
        services: [service('א', cost: 800), service('ב', cost: 12000)],
        width: 320,
        scale: 1.6,
        height: 3200,
        theme: theme,
      );
      expect(t.takeException(), isNull);
    }
  });
}
