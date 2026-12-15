import 'package:flutter/material.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../app_card.dart';
import '../icon_tile.dart';
import '../skeleton.dart';

/// The pieces shared by the four garage flows: add, claim, publish, sell.

/// One question, with the field and the button that answer it, on the same
/// tinted panel the plate check uses.
class FlowPanel extends StatelessWidget {
  const FlowPanel({
    super.key,
    required this.title,
    required this.body,
    required this.children,
  });

  final String title;
  final String body;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: context.colors.headerTint,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppText.h2.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: AppSpace.xs),
          Text(body, style: context.text.bodyMuted),
          const SizedBox(height: AppSpace.lg),
          ...children,
        ],
      ),
    );
  }
}

/// The car the flow is about, as the brand panel the car pages open with.
class FlowCarHeader extends StatelessWidget {
  const FlowCarHeader({
    super.key,
    required this.title,
    this.details = const [],
    this.footer,
  });

  final String title;

  /// Joined with a middle dot; blanks are dropped so no stray dot is left.
  final List<String> details;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = details.where((d) => d.trim().isNotEmpty).join(' · ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpace.xl),
      decoration: BoxDecoration(
        color: c.tealFill,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: c.onBrand),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title.trim().isEmpty ? 'הרכב שלכם' : title.trim(),
              style: AppText.h2
                  .copyWith(fontWeight: FontWeight.w800, color: c.onBrand),
            ),
            if (line.isNotEmpty) ...[
              const SizedBox(height: AppSpace.xs),
              Text(line, style: AppText.body.copyWith(color: c.onBrand)),
            ],
            if (footer != null) ...[
              const SizedBox(height: AppSpace.sm),
              footer!,
            ],
          ],
        ),
      ),
    );
  }
}

/// One plain fact beside an icon.
class FlowFact extends StatelessWidget {
  const FlowFact({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: Row(
          children: [
            IconTile(icon: icon, size: 32),
            const SizedBox(width: AppSpace.md),
            Expanded(child: Text(text, style: AppText.bodySm)),
          ],
        ),
      );
}

/// An answer instead of a form: the car is already listed, or is not there.
class FlowMessage extends StatelessWidget {
  const FlowMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: AppCard(
            padding: const EdgeInsets.all(AppSpace.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                HeroIcon(icon: icon),
                const SizedBox(height: AppSpace.lg),
                Text(title,
                    textAlign: TextAlign.center,
                    style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: AppSpace.xs),
                Text(body,
                    textAlign: TextAlign.center,
                    style: context.text.bodyMuted),
                if (action != null) ...[
                  const SizedBox(height: AppSpace.lg),
                  action!,
                ],
              ],
            ),
          ),
        ),
      );
}

class FlowLoading extends StatelessWidget {
  const FlowLoading({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'טוען את הרכב',
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: const [
            Skeleton(
                width: double.infinity, height: 116, radius: AppRadius.xxl),
            SizedBox(height: AppSpace.lg),
            Skeleton(width: double.infinity, height: 180, radius: AppRadius.xl),
          ],
        ),
      );
}
