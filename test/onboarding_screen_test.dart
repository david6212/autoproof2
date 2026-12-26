import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/constants/app_strings.dart';
import 'package:bonnetcheck/presentation/providers/onboarding_seen_provider.dart';
import 'package:bonnetcheck/presentation/screens/auth/onboarding_screen.dart';

/// The three opening screens, driven (12/2026).
Future<void> openIntro(
  WidgetTester t, {
  Size size = const Size(390, 844),
  double scale = 1,
  ThemeData? theme,
}) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  Widget stub(String s) => Scaffold(body: Text(s));
  await t.pumpWidget(
    MaterialApp.router(
      key: UniqueKey(),
      theme: theme ?? AppTheme.light,
      debugShowCheckedModeBanner: false,
      routerConfig: GoRouter(
        initialLocation: '/onboarding',
        routes: [
          GoRoute(
            path: '/onboarding',
            builder: (_, __) => const OnboardingScreen(),
          ),
          GoRoute(path: '/home', builder: (_, __) => stub('HOME')),
          GoRoute(path: '/legal', builder: (_, __) => stub('LEGAL')),
          GoRoute(path: '/login', builder: (_, __) => stub('LOGIN')),
        ],
      ),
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
  );
  await t.pumpAndSettle();
}

Future<void> nextSlide(WidgetTester t) async {
  await t.tap(find.text(AppStrings.continueBtn));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('finishing opens the app, not a sign-in form', (t) async {
    await openIntro(t);
    await nextSlide(t);
    await nextSlide(t);
    expect(find.text(AppStrings.continueBtn), findsNothing);
    await t.tap(find.text(AppStrings.onboardStart));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(await OnboardingSeen.get(), isTrue);
  });

  testWidgets('somebody with an account can go straight to it', (t) async {
    await openIntro(t);
    expect(
      find.text(AppStrings.onboardHaveAccount).hitTestable(),
      findsNothing,
    );
    await nextSlide(t);
    await nextSlide(t);
    await t.tap(find.text(AppStrings.onboardHaveAccount));
    await t.pumpAndSettle();
    expect(find.text('LOGIN'), findsOneWidget);
    expect(await OnboardingSeen.get(), isTrue);
  });

  testWidgets('the disclaimer is on the screen everybody meets', (t) async {
    await openIntro(t);
    expect(find.text(AppStrings.entryDisclaimer).hitTestable(), findsOneWidget);
    await t.tap(find.text(AppStrings.skip));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('starting from here says what browsing agrees to', (t) async {
    // The line lives on the sign-in screen, which this path no longer meets.
    await openIntro(t);
    await nextSlide(t);
    await nextSlide(t);
    expect(find.textContaining('אתם מאשרים את').hitTestable(), findsOneWidget);
    await t.tap(find.text('תנאי השימוש ומדיניות הפרטיות'));
    await t.pumpAndSettle();
    expect(find.text('LEGAL'), findsOneWidget);
  });

  testWidgets('the button stays where the thumb is', (t) async {
    await openIntro(t);
    final at = t.getCenter(find.byType(ElevatedButton));
    await nextSlide(t);
    expect(t.getCenter(find.byType(ElevatedButton)), at);
    // The first slide's words are gone, not only faded.
    expect(find.text(AppStrings.entryDisclaimer).hitTestable(), findsNothing);
    await nextSlide(t);
    expect(t.getCenter(find.byType(ElevatedButton)), at);
    // Nothing left to skip, and nothing invisible left to press.
    expect(find.text(AppStrings.skip).hitTestable(), findsNothing);
  });

  testWidgets('the camera is offered only where it exists', (t) async {
    // Both slides are read from one list, decided once per run, so the test
    // checks whichever platform the suite was started as.
    await openIntro(t);
    final android = defaultTargetPlatform == TargetPlatform.android;
    expect(find.textContaining('במצלמה'), android ? findsOneWidget : findsNothing);
  });

  testWidgets('a small phone with large text does not overflow', (t) async {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await openIntro(
        t,
        size: const Size(320, 568),
        scale: 1.6,
        theme: theme,
      );
      await nextSlide(t);
      await nextSlide(t);
      expect(t.takeException(), isNull);
    }
  });
}
