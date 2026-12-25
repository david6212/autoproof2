import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../presentation/providers/auth_provider.dart';
import '../core/constants/app_config.dart';
import '../core/utils/plate_reader.dart';
import '../presentation/providers/analytics_provider.dart';

// Auth
import '../presentation/screens/auth/splash_screen.dart';
import '../presentation/screens/auth/onboarding_screen.dart';
import '../presentation/screens/places/add_place_screen.dart';
import '../presentation/screens/places/place_detail_screen.dart';
import '../presentation/screens/places/write_review_screen.dart';
import '../presentation/screens/auth/login_screen.dart';
// Verify
import '../presentation/screens/verify/verify_phone_screen.dart';
// Buyer
import '../presentation/screens/buyer/home_screen.dart';
import '../presentation/screens/buyer/check_plate_screen.dart';
import '../presentation/screens/buyer/car_detail_screen.dart';
import '../presentation/screens/buyer/vehicle_history_screen.dart';
import '../presentation/screens/buyer/fuel_stations_screen.dart';
import '../presentation/screens/buyer/inspectors_screen.dart';
import '../presentation/screens/escort/escort_join_screen.dart';
import '../presentation/screens/escort/escort_list_screen.dart';
import '../presentation/screens/escort/escort_profile_screen.dart';
import '../presentation/screens/buyer/saved_screen.dart';
import '../presentation/screens/buyer/garage_screen.dart';
import '../presentation/screens/buyer/add_vehicle_screen.dart';
import '../presentation/screens/buyer/vehicle_detail_screen.dart';
import '../presentation/screens/buyer/publish_from_vehicle_screen.dart';
import '../presentation/screens/buyer/sell_vehicle_screen.dart';
import '../presentation/screens/buyer/claim_vehicle_screen.dart';
import '../presentation/screens/buyer/past_vehicles_screen.dart';
import '../presentation/screens/buyer/compare_screen.dart';
import '../presentation/screens/buyer/notifications_screen.dart';
import '../presentation/screens/buyer/reminders_screen.dart';
// Seller
import '../presentation/screens/seller/seller_home_screen.dart';
import '../presentation/screens/seller/create_listing_screen.dart';
import '../presentation/screens/seller/my_listing_screen.dart';
import '../presentation/screens/seller/edit_listing_screen.dart';
// Shared
import '../presentation/screens/shared/chat_list_screen.dart';
import '../core/guide/car_guide.dart' show Drive;
import '../presentation/screens/shared/car_guide_screen.dart';
import '../presentation/screens/shared/chat_screen.dart';
import '../presentation/screens/shared/profile_screen.dart';
import '../presentation/screens/shared/about_screen.dart';
import '../presentation/screens/shared/legal_screen.dart';
// Shells
import '../presentation/widgets/buyer_shell.dart';
import '../presentation/widgets/seller_shell.dart';
import '../core/theme/app_palette.dart';
import '../core/theme/app_text.dart';
import '../presentation/widgets/primary_button_widget.dart';

/// Routes that cannot work at all without an account.
///
/// A passport is private by security rule, so a signed-out visitor who follows
/// a link to one does not get a login prompt — they get a Firestore permission
/// error dressed as "we couldn't load this", with a retry button that can
/// never succeed. Better to say what is actually needed.
///
/// `/garage` itself is deliberately NOT here: it is a bottom tab, and a tab
/// that bounces you to a login screen is hostile. That screen lets a guest
/// look their own car up in the registry and offers to keep the result,
/// which is the invitation. It is the actions underneath that need the
/// account.
///
/// Nor are `/saved`, `/notifications` and the `/seller` flow, all of which do
/// need an account for their content. Each asks for one itself, in place and
/// with the reason visible: the first two show a `GuestPromptView`, and a
/// guest may walk the entire publish flow on purpose — the account is
/// required at the end, by `CreateListingController.publish`, where what it
/// is for is obvious. A redirect would be the worse version of a question
/// those screens already ask better.
///
/// `/chat/` is different, and is here: `ChatScreen` has no guest branch at
/// all. It reads the uid as an empty string and streams the thread anyway,
/// `chats` requires `isSignedIn()`, and the visitor is left with a permission
/// error under a retry button that can never succeed. The trailing slash
/// matters — `/chats`, the tab, stays open.
bool needsAccount(String location) {
  const gated = [
    '/garage/add',
    '/garage/claim',
    '/vehicle/',
    '/profile/past-vehicles',
    '/chat/',
  ];
  return gated.any(location.startsWith);
}

/// The account decision for one location, separated from the router so that it
/// can be tested at all.
///
/// It could not be before. The router exposed only [needsAccount] — the pure
/// half — and the tests dutifully covered that, while the half that actually
/// ran in front of users went unexercised. The suite stayed green for the
/// entire time the guard was doing nothing on a cold start.
///
/// [auth] arrives as the raw async value on purpose. "Still loading" is a
/// third answer, distinct from signed-out, and collapsing the two is its own
/// bug: a signed-in user opening the app on a link would be thrown to the
/// login screen during the first frames, every time.
String? accountRedirect(String location, AsyncValue<User?> auth) {
  if (!needsAccount(location)) return null;

  // Undecided. Let the screen build; [AuthRefresh] brings us back here the
  // moment the answer arrives.
  if (!auth.hasValue) return null;

  return auth.value == null ? '/login' : null;
}

/// Tells go_router to re-run its redirect once the auth answer arrives.
///
/// Without this the guard is decoration on a cold start. `redirect` runs once
/// per navigation, and a link opened from outside the app arrives while
/// `authStateProvider` is still loading — so [accountRedirect] rightly
/// declines to decide, and then nothing ever asks it again. The visitor is
/// left on a passport that cannot load, under a retry button that cannot
/// succeed.
class AuthRefresh extends ChangeNotifier {
  AuthRefresh(Ref ref) {
    _sub = ref.listen<AsyncValue<User?>>(
      authStateProvider,
      (_, __) => notifyListeners(),
    );
  }

  late final ProviderSubscription<AsyncValue<User?>> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}

/// Back navigation that survives being opened from a link.
///
/// A shared listing URL opens straight onto `/car/:id`, so there is nothing
/// on the stack to pop and a plain `context.pop()` is a dead button. Fall
/// back to the listings instead.
void popOrHome(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/home');
  }
}

/// The app's single Navigator, reachable from outside the widget tree below
/// it.
final rootNavigatorKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = AuthRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    // Exposed so things that live ABOVE the router — the analytics consent
    // sheet, which wraps the whole navigator — can still open a route-based
    // surface. `showModalBottomSheet` needs a Navigator in scope, and the
    // MaterialApp builder's own context sits above it.
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    // Without this, go_router draws its own page: the word "Page Not Found"
    // in English over a raw `GoException: no routes for location: …`. Every
    // listing link ever shared points at a document id, so a stale or mistyped
    // one is not a hypothetical — and a stack trace in a foreign language is
    // read as "the app is broken", not as "that car is gone".
    errorBuilder: (context, state) => _NotFoundScreen(location: state.uri.path),
    // Auto-logs a screen_view analytics event for every pushed route.
    // A do-nothing observer until analytics consent is granted — see
    // analytics_observer_provider. GoRouter accepts any NavigatorObserver.
    observers: [ref.watch(analyticsObserverProvider)],
    refreshListenable: refresh,
    redirect: (context, state) {
      // RULE 1 — the seller gate moved INTO the flow.
      //
      // It used to bounce anyone without a verified account away from
      // `/seller/create` before they saw anything, which is why the journey
      // was eight screens: three of them existed only to satisfy this
      // redirect. Verification now happens in step 1 (the registry check) and
      // step 4 (the phone), where the seller can see what they are for.
      // `CreateListingController.publish` refuses without both — the same
      // client-side strength the redirect had.
      // RULE 2 — the passport needs an account, because it is private by
      // security rule rather than by convention.
      return accountRedirect(
        state.matchedLocation,
        ref.read(authStateProvider),
      );
    },
    routes: [
      // Auth
      GoRoute(path: '/splash', builder: (c, s) => const SplashScreen()),
      GoRoute(path: '/onboarding', builder: (c, s) => const OnboardingScreen()),
      GoRoute(path: '/login', builder: (c, s) => const LoginScreen()),

      // Verify. Only the phone step is still a screen of its own; the role
      // question and the ownership check live inside the publish flow now.
      GoRoute(
        path: '/verify/phone',
        builder: (c, s) => const VerifyPhoneScreen(),
      ),

      // Buyer shell (with bottom TabBar)
      ShellRoute(
        builder: (c, s, child) => BuyerShell(child: child),
        routes: [
          GoRoute(path: '/home', builder: (c, s) => const HomeScreen()),
          GoRoute(path: '/garage', builder: (c, s) => const GarageScreen()),
          GoRoute(path: '/fuel', builder: (c, s) => const FuelStationsScreen()),
          GoRoute(path: '/chats', builder: (c, s) => const ChatListScreen()),
          GoRoute(path: '/profile', builder: (c, s) => const ProfileScreen()),
        ],
      ),

      // Saved gave up its tab to the garage and is now reached from two
      // places — the Home header and the profile menu. So it is pushed rather
      // than living in the shell: a back arrow returns to whichever one you
      // came from, where a fixed highlighted tab would be wrong half the time.
      GoRoute(path: '/saved', builder: (c, s) => const SavedScreen()),

      // Check any car by its plate. Open to guests on purpose: it is the one
      // thing this app can do for somebody who has not signed up, has no
      // listing in front of them, and is standing next to a stranger's car.
      //
      // A plate arriving from inside the app travels as `extra`, never in the
      // address: on the web the address is browser history, and the screen
      // promises the number is kept nowhere, the device included.
      GoRoute(
        path: '/check',
        builder:
            (c, s) =>
                s.extra is PlateToCheck
                    ? CheckPlateScreen(
                      initialPlate: (s.extra as PlateToCheck).digits,
                      autoCheck: true,
                      scanned: (s.extra as PlateToCheck).scanned,
                    )
                    : s.extra is String
                    ? CheckPlateScreen(
                      initialPlate: s.extra as String,
                      autoCheck: true,
                    )
                    : CheckPlateScreen(
                      initialPlate: s.uri.queryParameters['plate'],
                    ),
      ),

      // Passport screens (no TabBar — pushed, with a back arrow)
      GoRoute(path: '/garage/add', builder: (c, s) => const AddVehicleScreen()),
      // General reading about dashboards and services; needs no account.
      GoRoute(
        path: '/car-guide',
        builder: (c, s) => CarGuideScreen(drive: s.extra as Drive?),
      ),
      GoRoute(
        path: '/vehicle/:id',
        builder:
            (c, s) => VehicleDetailScreen(vehicleId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/vehicle/:id/publish',
        builder:
            (c, s) =>
                PublishFromVehicleScreen(vehicleId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/vehicle/:id/sell',
        builder:
            (c, s) => SellVehicleScreen(vehicleId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/garage/claim',
        builder: (c, s) => const ClaimVehicleScreen(),
      ),
      GoRoute(
        path: '/profile/past-vehicles',
        builder: (c, s) => const PastVehiclesScreen(),
      ),

      // Car screens (no TabBar)
      GoRoute(
        path: '/car/:id',
        builder: (c, s) => CarDetailScreen(carId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/car/:id/history',
        builder: (c, s) => VehicleHistoryScreen(carId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/chat/:chatId',
        builder: (c, s) => ChatScreen(chatId: s.pathParameters['chatId']!),
      ),
      GoRoute(
        path: '/inspectors/:carId',
        builder: (c, s) => InspectorsScreen(carId: s.pathParameters['carId']!),
      ),
      GoRoute(
        path: '/reminders',
        builder: (c, s) => const RemindersScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (c, s) => const NotificationsScreen(),
      ),
      // Outside the tab shell: the comparison is a full-width table and the
      // nav bar would eat the room it needs.
      GoRoute(path: '/compare', builder: (c, s) => const CompareScreen()),

      // ---- Garages and car washes ----
      // Public to read: a buyer looking a garage up should not have to sign in
      // first. Writing a review does need an account, and the screen asks.
      // Before `/place/:placeId`, or "add" would be read as a place id.
      GoRoute(
        path: '/place/add',
        builder:
            (c, s) => AddPlaceScreen(
              initialCategory: s.uri.queryParameters['category'],
              initialName: s.uri.queryParameters['name'],
            ),
      ),
      GoRoute(
        path: '/place/:placeId',
        builder:
            (c, s) => PlaceDetailScreen(placeId: s.pathParameters['placeId']!),
      ),
      GoRoute(
        path: '/place/:placeId/review',
        builder:
            (c, s) => WriteReviewScreen(
              placeId: s.pathParameters['placeId']!,
              vehicleId: s.uri.queryParameters['vehicleId'],
              serviceRecordIds:
                  s.uri.queryParameters['serviceIds']?.split(',') ?? const [],
            ),
      ),

      // Outside the shell: a form with a tab bar under it is one stray tap
      // from losing what was typed.
      GoRoute(
        path: '/seller/listing/edit',
        builder: (c, s) => const EditListingScreen(),
      ),

      // Seller shell
      ShellRoute(
        builder: (c, s, child) => SellerShell(child: child),
        routes: [
          GoRoute(path: '/seller', builder: (c, s) => const SellerHomeScreen()),
          GoRoute(
            path: '/seller/listing',
            builder: (c, s) => const MyListingScreen(),
          ),
          GoRoute(
            path: '/seller/create',
            builder: (c, s) => const CreateListingScreen(),
          ),
        ],
      ),

      // Professional escorts — registered only when the feature is on.
      //
      // Not a guard that redirects: the routes are absent. A `/escort/x` link
      // shared while the feature was on would otherwise reach a screen after
      // it was turned off, and the flag is a legal hold (see
      // `AppConfig.escortEnabled`) rather than a preference.
      if (AppConfig.escortEnabled) ...[
        GoRoute(path: '/escort', builder: (c, s) => const EscortListScreen()),
        GoRoute(
          path: '/escort/join',
          builder: (c, s) => const EscortJoinScreen(),
        ),
        GoRoute(
          path: '/escort/:proId',
          builder:
              (c, s) => EscortProfileScreen(proId: s.pathParameters['proId']!),
        ),
      ],

      // Shared
      GoRoute(path: '/about', builder: (c, s) => const AboutScreen()),
      GoRoute(path: '/legal', builder: (c, s) => const LegalScreen()),
      GoRoute(
        path: '/legal/:docId',
        builder: (c, s) => LegalDocScreen(docId: s.pathParameters['docId']!),
      ),
    ],
  );
});

/// Shown for any address the app does not recognise.
///
/// Deliberately says nothing about routes, exceptions or paths: the person
/// holding a dead link did not type it, they were sent it, and the only useful
/// things to tell them are that the page is not there and where to go instead.
class _NotFoundScreen extends StatelessWidget {
  const _NotFoundScreen({required this.location});

  final String location;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.travel_explore_outlined,
                  size: 56,
                  color: context.colors.teal,
                ),
                const SizedBox(height: 16),
                const Text('הדף הזה לא קיים', style: AppText.h2),
                const SizedBox(height: 8),
                Text(
                  'ייתכן שהקישור ישן, או שהמודעה הוסרה על ידי המוכר.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.colors.textMuted),
                ),
                const SizedBox(height: 24),
                PrimaryButton(
                  label: 'למסך הבית',
                  onPressed: () => context.go('/home'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
