import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'icon_tile.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_text.dart';

/// A full-screen, centered "sign in to continue" prompt shown on tabs that
/// only make sense for a signed-in user (Saved, Chats, Profile) when the
/// visitor is browsing as a guest.
class GuestPromptView extends StatelessWidget {
  const GuestPromptView({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.iconWidget,
    this.fillHeight = true,
  });

  /// False when the prompt shares a scrolling page with other rows — the
  /// profile tab puts the measurement switch and the legal documents beneath
  /// it, and a [Center] that fills the viewport would push them off-screen.

  final IconData icon;

  /// Drawn instead of [icon] when the mark isn't a Material glyph.
  final Widget? iconWidget;
  final String title;
  final String body;

  final bool fillHeight;

  @override
  Widget build(BuildContext context) {
    if (!fillHeight) return _content(context);
    return Center(child: _content(context));
  }

  Widget _content(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            HeroIcon(icon: icon, child: iconWidget),
            const SizedBox(height: AppSpace.xl),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppText.h1.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              body,
              textAlign: TextAlign.center,
              style: context.text.bodyMuted,
            ),
            const SizedBox(height: AppSpace.xl),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: () => context.push('/login'),
                icon: const Icon(Icons.login_rounded, size: 20),
                label: const Text('התחברות'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
