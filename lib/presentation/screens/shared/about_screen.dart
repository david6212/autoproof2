import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/constants/app_config.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/app_card.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/support_contact.dart';

/// What the app does, and — with the same weight — what it does not.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  // Each line must describe what the app actually does — no service we don't
  // provide, no check we don't run. See BUSINESS_ROADMAP section 10.
  static const _does = [
    (
      Icons.verified_user_outlined,
      'השוואה למרשם הרכב',
      'מספר הרישוי של כל מודעה מושווה למידע הזמין במרשם הרכב הממשלתי, והמוכר מסומן לפי הסיווג שבחר — בעלים פרטי, סוכן או סוחר. איננו מאמתים זהות או בעלות.'
    ),
    (
      Icons.assignment_outlined,
      'נתונים רשמיים',
      'ק"מ, טסט, בעלות ותוקף רישיון — ישירות ממשרד התחבורה, בחינם.'
    ),
    (
      Icons.build_outlined,
      'מכוני בדיקה מורשים',
      'רשימת מכוני הבדיקה המורשים של משרד התחבורה, עם מפה וניווט. הבדיקה וההתקשרות נעשות ישירות מולם.'
    ),
    (
      Icons.chat_bubble_outline,
      'צ\'אט באפליקציה',
      // Not "no middlemen": agents and dealers publish here too, and the
      // first card says so.
      'שיחה ישירה עם מי שפרסם את המודעה, בתוך האפליקציה.'
    ),
  ];

  /// Section 3 of the terms, in short. Kept in step with it by a test.
  static const _doesNot = [
    'את זהותו של המוכר',
    'שהמוכר הוא בעל הרכב או מורשה למכור אותו',
    'את מצבו המכני של הרכב, היסטוריית התאונות המלאה שלו, עיקולים או שעבודים',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('אודות'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.xl),
              decoration: BoxDecoration(
                color: c.headerTint,
                borderRadius: BorderRadius.circular(AppRadius.xxl),
              ),
              child: Column(
                children: [
                  const BrandLogo(size: 92, withWordmark: true),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    AppStrings.tagline,
                    textAlign: TextAlign.center,
                    style: AppText.subtitle.copyWith(color: c.tealText2),
                  ),
                ],
              ),
            ),
            const _Heading('מה האפליקציה עושה'),
            AppCard(
              child: Column(
                children: [
                  for (final (i, l) in _does.indexed) ...[
                    if (i > 0)
                      Divider(height: AppSpace.xl + 1, color: c.cardBorder),
                    _DoesRow(icon: l.$1, title: l.$2, body: l.$3),
                  ],
                ],
              ),
            ),
            const _Heading('מה לא בדקנו'),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in _doesNot)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.sm),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Icon(Icons.remove_circle_outline,
                                size: 17, color: c.textMuted),
                          ),
                          const SizedBox(width: AppSpace.sm),
                          Expanded(child: Text(line, style: AppText.body)),
                        ],
                      ),
                    ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    'בדקו מסמכים מול המוכר ובצעו בדיקה עצמאית לפני כל עסקה.',
                    style: AppText.bodySm.copyWith(
                        color: c.tealText, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            AppCard(
              padding: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    _LinkRow(
                      icon: Icons.gavel_outlined,
                      label: 'תנאי שימוש, פרטיות ונהלים',
                      onTap: () => context.push('/legal'),
                    ),
                    // Hidden until somebody can actually be reached.
                    if (SupportContact.isAvailable) ...[
                      Divider(height: 1, color: c.cardBorder),
                      _LinkRow(
                        icon: Icons.support_agent_outlined,
                        label: 'צרו קשר',
                        onTap: () => SupportRow.contact(context),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            Text(
              'גרסה ${AppConfig.appVersion}',
              textAlign: TextAlign.center,
              style: context.text.captionSubtle,
            ),
            const SizedBox(height: AppSpace.lg),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            const EdgeInsets.only(top: AppSpace.xl, bottom: AppSpace.md),
        child: Semantics(
          header: true,
          child: Text(text,
              style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
        ),
      );
}

class _DoesRow extends StatelessWidget {
  const _DoesRow({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconTile(icon: icon, size: 42),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style:
                      AppText.subtitle.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(body, style: context.text.bodySmMuted),
            ],
          ),
        ),
      ],
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow(
      {required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg, vertical: AppSpace.md),
        child: Row(
          children: [
            IconTile(icon: icon),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Text(label,
                  style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
            ),
            Icon(Icons.chevron_right, color: context.colors.textSubtle),
          ],
        ),
      ),
    );
  }
}
