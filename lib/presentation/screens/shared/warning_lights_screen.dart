import 'package:flutter/material.dart';

import '../../../core/constants/warning_lights.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/app_card.dart';

/// "What does this light mean?" — the common dashboard lights, by urgency.
///
/// Works with no account and no car: somebody staring at an orange light at
/// a junction should not have to sign up first.
class WarningLightsScreen extends StatelessWidget {
  const WarningLightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('מה אומרת הנורה?')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpace.lg),
        children: [
          Text(
            'הנורות הנפוצות בלוח המחוונים, לפי התקן הבינלאומי ISO 2575 '
            'שרוב היצרנים משתמשים בו. האיורים כאן הם שלנו ולא הסמל המדויק '
            'ברכב. הסמל והמשמעות המדויקים ברכב שלכם נמצאים בספר הרכב.',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpace.md),
          for (final u in LightUrgency.values) ...[
            const SizedBox(height: AppSpace.md),
            Text(u.heading, style: AppText.title),
            const SizedBox(height: AppSpace.sm),
            for (final l in warningLights.where((l) => l.urgency == u))
              WarningLightTile(light: l),
          ],
        ],
      ),
    );
  }
}

/// One light: the symbol and its name, opening to the meaning and what to do.
class WarningLightTile extends StatefulWidget {
  const WarningLightTile({super.key, required this.light});

  final WarningLight light;

  @override
  State<WarningLightTile> createState() => _WarningLightTileState();
}

class _WarningLightTileState extends State<WarningLightTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l = widget.light;
    final c = _color(context, l.color);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpace.md),
        onTap: () => setState(() => _open = !_open),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 52,
                  child: Center(
                    child: l.icon != null
                        ? Icon(l.icon, color: c, size: 26)
                        : Text(
                            l.badge ?? '',
                            style: AppText.bodySm.copyWith(
                              color: c,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    l.name,
                    style: AppText.bodySm.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  color: context.colors.textSubtle,
                ),
              ],
            ),
            if (_open) ...[
              const SizedBox(height: AppSpace.sm),
              Text(l.meaning, style: AppText.bodySm),
              const SizedBox(height: AppSpace.xs),
              Text(
                'מה לעשות: ${l.whatToDo}',
                style: AppText.bodySm.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static Color _color(BuildContext context, LightColor c) => switch (c) {
        LightColor.red => context.colors.errorRed,
        LightColor.amber => context.colors.starColor,
        LightColor.green => context.colors.teal,
        LightColor.blue => context.colors.agentBlue,
      };
}
