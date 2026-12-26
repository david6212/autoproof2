import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/constants/app_config.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/constants/legal_info.dart';
import '../../../core/utils/phone_formatter.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../providers/analytics_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/seller_verification_provider.dart';
import '../../providers/vehicle_draft_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/primary_button_widget.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/icon_tile.dart';
import '../../../core/theme/app_dimens.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  bool _socialLoading = false;

  @override
  void dispose() {
    _phoneController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  /// Where a completed sign-in lands.
  ///
  /// Home, unless the visitor was in the middle of something before we asked
  /// them to sign in — a listing they were about to publish, or a passport
  /// they had just built. Dropping either on Home loses the thread at the
  /// exact moment they were promised their work would be kept.
  String get _destination {
    // A listing half-written outranks everything: the visitor was one tap
    // from publishing and signed in only because we asked them to.
    if (ref.read(sellerVerificationControllerProvider).carData != null) {
      return '/seller/create';
    }
    return ref.read(vehicleDraftProvider) == null ? '/home' : '/garage';
  }

  /// Runs a Google/Apple sign-in action, then routes on success.
  Future<void> _social(Future<void> Function() action) async {
    setState(() => _socialLoading = true);
    try {
      await action();
      if (!mounted) return;
      ref.read(analyticsHelperProvider).loginCompleted();
      context.go(_destination);
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => _socialLoading = false);
      // Closing the provider's popup isn't a failure — say nothing.
      if (e.code == 'popup-closed-by-user' ||
          e.code == 'cancelled-popup-request' ||
          e.code == 'web-context-canceled' ||
          e.code == 'canceled') {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_socialError(e.code))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _socialLoading = false);
      final leaving = leavingMessage(e);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(leaving ?? 'ההתחברות נכשלה. נסו שוב.'),
        // The end of a deletion is worth more than four seconds.
        duration: Duration(seconds: leaving == null ? 4 : 12),
      ));
    }
  }

  /// Tells the user what actually happened. "Try again" is wrong advice for a
  /// provider that isn't switched on, or for an email already used elsewhere.
  String _socialError(String code) => switch (code) {
    'operation-not-allowed' =>
      'שיטת ההתחברות הזו עדיין לא זמינה. נסו עם Google או עם מספר טלפון.',
    'account-exists-with-different-credential' =>
      'קיים כבר חשבון עם האימייל הזה. התחברו בשיטה שבה נרשמתם.',
    'network-request-failed' => 'אין חיבור לאינטרנט. בדקו ונסו שוב.',
    'too-many-requests' => 'יותר מדי ניסיונות. נסו שוב מאוחר יותר.',
    _ => 'ההתחברות נכשלה. נסו שוב.',
  };

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(phoneAuthControllerProvider);
    final controller = ref.read(phoneAuthControllerProvider.notifier);

    // Navigate home once verified.
    ref.listen<PhoneAuthState>(phoneAuthControllerProvider, (prev, next) {
      if (next.step == PhoneAuthStep.verified) {
        ref.read(analyticsHelperProvider).loginCompleted();
        context.go(_destination);
      }
    });

    final isCodeStep = state.step == PhoneAuthStep.enterCode;

    return Scaffold(
      // No app bar: the mark is the identity here, and a title bar repeating
      // the name above the logo just pushed the form down.
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    // Same mark as the splash screen (shield + car + check),
                    // on a white panel. At 132px it was half the screen
                    // and pushed the one thing to do here below the fold.
                    const AppCard(
                      padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
                      radius: AppRadius.xxl,
                      child: BrandLogo(size: 92, withWordmark: true),
                    ),
                    const SizedBox(height: AppSpace.md),
                    Text(
                      AppStrings.tagline,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.colors.tealText2,
                      ),
                    ),
                    const SizedBox(height: 26),
                    Text(
                      isCodeStep ? 'הזינו את הקוד שקיבלתם' : 'התחברות',
                      textAlign: TextAlign.center,
                      style: AppText.h1.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isCodeStep
                          ? 'שלחנו קוד בן 6 ספרות אל '
                              '${PhoneFormatter.local(state.phoneE164)}'
                          : AppConfig.phoneAuthEnabled
                              ? 'בלחיצה אחת עם חשבון Google, או במספר טלפון.'
                              : 'בלחיצה אחת, עם חשבון Google.',
                      textAlign: TextAlign.center,
                      style: context.text.bodyMuted,
                    ),
                    if (!isCodeStep) ...[
                      const SizedBox(height: AppSpace.xl),
                      // What an account adds, in three things the app does
                      // today. Browsing never needs one — the button under
                      // these says so.
                      const _Gain(
                        icon: Icons.directions_car_rounded,
                        text: 'תיק רכב עם טיפולים, קבלות ותזכורות',
                      ),
                      const _Gain(
                        icon: Icons.check_rounded,
                        text: 'שמירת רכבים והשוואה ביניהם',
                      ),
                      const _Gain(
                        icon: Icons.chat_bubble_outline_rounded,
                        text: 'שיחה עם מוכרים בתוך האפליקציה',
                      ),
                    ],
                    const SizedBox(height: AppSpace.lg),

                    // ---- Google first ----
                    //
                    // It is the only route that works today: phone verification is
                    // broken and Apple has no provider behind it. Ordering is the
                    // whole fix here — the SMS field was the first and loudest thing
                    // on the screen, and it is the one that fails.
                    if (!isCodeStep) ...[
                      _SocialButton(
                        label: 'המשיכו עם Google',
                        leading: Image.asset(
                          'assets/google_g.png',
                          width: 22,
                          height: 22,
                        ),
                        background: context.colors.surface,
                        foreground: context.colors.textPrimary,
                        border: true,
                        loading: _socialLoading,
                        onPressed:
                            () => _social(
                              () =>
                                  ref
                                      .read(authRepositoryProvider)
                                      .signInWithGoogle(),
                            ),
                      ),
                      // Apple's mark inverts with the theme, which is both what
                      // Apple's own guidance asks for and the only way this button
                      // stays visible: the old hard-coded #111111 sat on a #101312
                      // page in the dark theme — a contrast ratio of about 1.01,
                      // i.e. an invisible button.
                      if (AppConfig.appleSignInEnabled) ...[
                        const SizedBox(height: 10),
                        Builder(
                          builder: (context) {
                            final onDark =
                                Theme.of(context).brightness == Brightness.dark;
                            final bg =
                                onDark
                                    ? context.colors.onBrand
                                    : const Color(0xFF111111);
                            final fg =
                                onDark
                                    ? const Color(0xFF111111)
                                    : context.colors.onBrand;
                            return _SocialButton(
                              label: 'המשיכו עם Apple',
                              leading: Icon(Icons.apple, color: fg, size: 22),
                              background: bg,
                              foreground: fg,
                              loading: _socialLoading,
                              onPressed:
                                  () => _social(
                                    () =>
                                        ref
                                            .read(authRepositoryProvider)
                                            .signInWithApple(),
                                  ),
                            );
                          },
                        ),
                      ],
                      // Nothing to divide Google from when the phone route is
                      // off, and a lone divider under a single button reads as
                      // something failing to load.
                      if (AppConfig.phoneAuthEnabled) ...[
                        const SizedBox(height: 20),
                        const _OrDivider(),
                        const SizedBox(height: 16),
                      ],
                    ],

                    // ---- and the phone route, second ----
                    if (AppConfig.phoneAuthEnabled && !isCodeStep)
                      _PhoneField(controller: _phoneController)
                    else if (isCodeStep)
                      _CodeField(controller: _codeController),

                    if (state.error != null) ...[
                      const SizedBox(height: 16),
                      _ErrorBanner(message: state.error!),
                    ],

                    const SizedBox(height: 16),
                    // Outlined rather than filled while it sits below Google: two
                    // buttons of equal weight is not a recommendation, and this is
                    // the route that currently fails.
                    if (isCodeStep)
                      PrimaryButton(
                        label: 'אמת קוד',
                        loading: state.loading,
                        onPressed: () {
                          FocusScope.of(context).unfocus();
                          controller.verifyCode(_codeController.text.trim());
                        },
                      )
                    else if (AppConfig.phoneAuthEnabled)
                      SizedBox(
                        height: 52,
                        child: OutlinedButton(
                          // A neutral border, not the theme's brand green. Reordering
                          // alone did not finish the job: the themed outline was
                          // louder than Google's grey-bordered white button above it,
                          // so the eye still landed on the route that fails.
                          style: OutlinedButton.styleFrom(
                            foregroundColor: context.colors.textPrimary,
                            side: BorderSide(color: context.colors.cardBorder),
                          ),
                          onPressed:
                              state.loading
                                  ? null
                                  : () {
                                    FocusScope.of(context).unfocus();
                                    controller.sendCode(
                                      _phoneController.text.trim(),
                                    );
                                  },
                          child: Text(
                            state.loading ? 'שולח…' : AppStrings.sendCode,
                          ),
                        ),
                      ),

                    if (isCodeStep) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed:
                            state.loading
                                ? null
                                : () {
                                  _codeController.clear();
                                  controller.reset();
                                },
                        child: const Text('שנה מספר טלפון'),
                      ),
                    ] else ...[
                      const SizedBox(height: 12),
                      // The arrow used to be the character ←. Heebo does not carry
                      // it, and Flutter's web engine answers a missing glyph by
                      // downloading a Noto fallback from fonts.gstatic.com at
                      // runtime — which is the exact request HALT-5 was closed by
                      // bundling the fonts to stop. A Material icon is drawn from
                      // the bundled icon font.
                      TextButton.icon(
                        onPressed: () => context.go('/home'),
                        icon: const Icon(Icons.arrow_back, size: 18),
                        label: const Text('גלשו בלי להתחבר'),
                      ),
                      // Only shown once the documents actually exist — a consent
                      // line pointing at nothing is worse than no line.
                      if (LegalInfo.isPublished) ...[
                        const SizedBox(height: 4),
                        const _ConsentNote(),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Consent line under the sign-in options. Deliberately one plain button
/// rather than inline tappable spans: `TextSpan` needs a `TapGestureRecognizer`
/// per link, which has to be disposed, and this screen rebuilds on every
/// keystroke in the phone field.
class _ConsentNote extends StatelessWidget {
  const _ConsentNote();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'בהתחברות או בגלישה אתם מאשרים את',
          textAlign: TextAlign.center,
          style: context.text.micro,
        ),
        TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 2),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => context.push('/legal'),
          child: Text(
            'תנאי השימוש ומדיניות הפרטיות',
            style: TextStyle(fontSize: 11.5, color: context.colors.tealText2),
          ),
        ),
      ],
    );
  }
}

class _PhoneField extends StatelessWidget {
  const _PhoneField({required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.phone,
      textDirection: TextDirection.ltr,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d+]')),
        LengthLimitingTextInputFormatter(15),
      ],
      decoration: const InputDecoration(
        labelText: 'מספר טלפון',
        hintText: '50-1234567',
        hintTextDirection: TextDirection.ltr,
        prefixText: '+972 ',
      ),
    );
  }
}

class _CodeField extends StatelessWidget {
  const _CodeField({required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLength: 6,
      style: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.bold,
        letterSpacing: 12,
      ),
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      decoration: const InputDecoration(counterText: '', hintText: '••••••'),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Divider(color: context.colors.cardBorder)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('או', style: TextStyle(color: context.colors.textSubtle)),
        ),
        Expanded(child: Divider(color: context.colors.cardBorder)),
      ],
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({
    required this.label,
    required this.leading,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.border = false,
    this.loading = false,
  });

  final String label;
  final Widget leading;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;
  final bool border;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      width: double.infinity,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          elevation: 0,
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            side:
                border
                    ? BorderSide(color: context.colors.cardBorder, width: 1.5)
                    : BorderSide.none,
          ),
        ),
        onPressed: loading ? null : onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            leading,
            const SizedBox(width: 10),
            // Flexible, so a longer label at a larger text size shortens
            // instead of running off the end of its own button.
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.colors.errorBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: context.colors.errorRed, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: context.colors.errorRed),
            ),
          ),
        ],
      ),
    );
  }
}

/// One thing an account adds, as a row.
class _Gain extends StatelessWidget {
  const _Gain({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Row(
        children: [
          IconTile(icon: icon, size: 32),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Text(text,
                style: AppText.bodySm.copyWith(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
