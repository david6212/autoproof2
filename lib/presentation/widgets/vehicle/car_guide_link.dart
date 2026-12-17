import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/guide/car_guide.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../app_card.dart';
import '../icon_tile.dart';

/// The way to the guide, from wherever a car is on screen.
class CarGuideLink extends StatelessWidget {
  const CarGuideLink({super.key, this.drive});

  /// Opens the guide on what this car has.
  final Drive? drive;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => context.push('/car-guide', extra: drive),
      child: Row(
        children: [
          const IconTile(icon: Icons.menu_book_outlined, size: 40),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('נדלקה נורה?',
                    style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: AppSpace.xxs),
                Text('מה כל נורה אומרת, ומה מחליפים בטיפול',
                    style: context.text.caption),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: context.colors.textSubtle),
        ],
      ),
    );
  }
}
