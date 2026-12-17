import 'package:flutter/material.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/guide/car_guide.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/app_card.dart';
import '../../widgets/vehicle/light_glyph.dart';

/// Dashboard lights, and what a service replaces.
class CarGuideScreen extends StatefulWidget {
  const CarGuideScreen({super.key, this.drive});

  /// The engine to open on, when it was reached from a car.
  final Drive? drive;

  @override
  State<CarGuideScreen> createState() => _CarGuideScreenState();
}

class _CarGuideScreenState extends State<CarGuideScreen> {
  late Drive? _drive = widget.drive;

  static (String, String, Color) _group(LightLevel level, AppPalette c) =>
      switch (level) {
        LightLevel.stop => (
            'אדום: עוצרים ובודקים',
            'עצרו במקום בטוח מחוץ לנתיב הנסיעה, ורק אז בדקו.',
            c.errorRed,
          ),
        LightLevel.check => (
            'כתום: בודקים בהקדם',
            'בדרך כלל אפשר להמשיך לנסוע בזהירות ולקבוע בדיקה.',
            c.warnText,
          ),
        LightLevel.info => (
            'ירוק, כחול או לבן: מידע',
            'משהו פועל. זו לא תקלה.',
            c.tealText2,
          ),
      };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lights = dashboardLights.where((l) => l.appliesTo(_drive));

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: () => popOrHome(context)),
          title: const Text('מדריך לרכב'),
          bottom: const TabBar(
            tabs: [Tab(text: 'נורות אזהרה'), Tab(text: 'מה מחליפים')],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg, AppSpace.md, AppSpace.lg, 0),
                child: Row(
                  children: [
                    for (final d in [null, ...Drive.values])
                      Padding(
                        padding:
                            const EdgeInsetsDirectional.only(end: AppSpace.sm),
                        child: ChoiceChip(
                          label: Text(d?.label ?? 'הכול'),
                          selected: _drive == d,
                          onSelected: (_) => setState(() => _drive = d),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    ListView(
                      key: const PageStorageKey('lights'),
                      padding: const EdgeInsets.all(AppSpace.lg),
                      children: [
                        Text(
                          'ההסבר כאן כללי, והסימן ברכב שלכם יכול להיראות קצת '
                          'אחרת. ספר הרכב הוא הקובע.',
                          style: context.text.caption,
                        ),
                        for (final level in LightLevel.values) ...[
                          _GroupHead(_group(level, c)),
                          for (final l
                              in lights.where((l) => l.level == level)) ...[
                            _LightCard(light: l, color: _group(level, c).$3),
                            const SizedBox(height: AppSpace.sm),
                          ],
                        ],
                      ],
                    ),
                    ListView(
                      key: const PageStorageKey('parts'),
                      padding: const EdgeInsets.all(AppSpace.lg),
                      children: [
                        Text(
                          'מתי מחליפים כל דבר תלוי בדגם ובמנוע. המרווחים '
                          'כתובים בספר הרכב, בפרק על טיפולים תקופתיים.',
                          style: context.text.caption,
                        ),
                        const SizedBox(height: AppSpace.md),
                        for (final p
                            in serviceParts.where((p) => p.appliesTo(_drive)))
                          _PartCard(p),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PartCard extends StatelessWidget {
  const _PartCard(this.part);
  final ServicePart part;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.sm),
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(part.name,
                  style:
                      AppText.subtitle.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: AppSpace.xs),
              Text(part.what, style: context.text.bodySmMuted),
            ],
          ),
        ),
      );
}

class _GroupHead extends StatelessWidget {
  const _GroupHead(this.group);
  final (String, String, Color) group;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpace.lg, bottom: AppSpace.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(group.$1,
                style: AppText.title
                    .copyWith(fontWeight: FontWeight.w800, color: group.$3)),
            const SizedBox(height: AppSpace.xxs),
            Text(group.$2, style: context.text.caption),
          ],
        ),
      );
}

class _LightCard extends StatelessWidget {
  const _LightCard({required this.light, required this.color});
  final DashboardLight light;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: LightGlyphIcon(light.glyph, color: color),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(light.name,
                    style:
                        AppText.subtitle.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: AppSpace.xxs),
                Text(light.meaning, style: context.text.bodySmMuted),
                const SizedBox(height: AppSpace.xs),
                Text(light.action,
                    style:
                        AppText.bodySm.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
