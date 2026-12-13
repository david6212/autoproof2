import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/constants/legal_docs.dart';
import 'package:bonnetcheck/presentation/screens/shared/about_screen.dart';
import 'package:bonnetcheck/presentation/screens/shared/legal_screen.dart';

/// Redesign pass 9 — the about screen and the legal documents.
void main() {
  Future<void> open(WidgetTester t, String path,
      {double textScale = 1, double width = 390}) async {
    t.view.physicalSize = Size(width * 2, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final router = GoRouter(initialLocation: path, routes: [
      GoRoute(
          path: '/home', builder: (_, __) => const Scaffold(body: Text('HOME'))),
      GoRoute(path: '/about', builder: (_, __) => const AboutScreen()),
      GoRoute(path: '/legal', builder: (_, __) => const LegalScreen()),
      GoRoute(
          path: '/legal/:id',
          builder: (_, s) => LegalDocScreen(docId: s.pathParameters['id']!)),
    ]);
    await t.pumpWidget(MaterialApp.router(
      theme: AppTheme.light,
      routerConfig: router,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
    ));
    await t.pumpAndSettle();
  }

  for (final doc in LegalDocs.all) {
    testWidgets('${doc.id}: every word of the document is on the page',
        (t) async {
      // The design may change around it; the text is the document.
      await open(t, '/legal/${doc.id}');
      for (final s in doc.sections) {
        expect(find.text(s.heading), findsOneWidget, reason: s.heading);
        for (final p in s.paragraphs) {
          final shown = p.startsWith('• ') ? p.substring(2) : p;
          expect(find.text(shown), findsWidgets, reason: shown);
        }
      }
    });

    testWidgets('${doc.id}: fits a narrow phone at large text', (t) async {
      await open(t, '/legal/${doc.id}', textScale: 1.5, width: 320);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('the contents jump to a clause', (t) async {
    final doc = LegalDocs.byId(LegalDocs.privacy)!;
    final heading = doc.sections[10].heading;
    await open(t, '/legal/${LegalDocs.privacy}');
    expect(t.getTopLeft(find.text(heading)).dy, greaterThan(800));

    await t.tap(find.text('תוכן העניינים'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text(heading).first);
    await t.pumpAndSettle();
    await t.tap(find.text(heading).first);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text(heading).last).dy, inInclusiveRange(0, 200));
  });

  for (final path in ['/about', '/legal', '/legal/privacy']) {
    testWidgets('$path opened from a link still has a way out', (t) async {
      await open(t, path);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
    });
  }

  testWidgets('about says what was not checked, in step with the terms',
      (t) async {
    await open(t, '/about');
    await t.scrollUntilVisible(find.text('מה לא בדקנו'), 200,
        scrollable: find.byType(Scrollable).first);
    final terms = LegalDocs.byId(LegalDocs.terms)!
        .sections
        .expand((s) => s.paragraphs)
        .join(' ');
    for (final claim in [
      'את זהותו של המוכר',
      'שהמוכר הוא בעל הרכב או מורשה למכור אותו',
      'את מצבו המכני של הרכב',
      'בדקו מסמכים מול המוכר ובצעו בדיקה עצמאית לפני כל עסקה.',
    ]) {
      expect(terms, contains(claim));
      expect(find.textContaining(claim, skipOffstage: false), findsOneWidget);
    }
  });

  testWidgets('about promises neither trust nor the absence of dealers',
      (t) async {
    await open(t, '/about');
    expect(find.textContaining('שכבות אמון', skipOffstage: false), findsNothing);
    expect(
        find.textContaining('בלי מתווכים', skipOffstage: false), findsNothing);
  });
}
