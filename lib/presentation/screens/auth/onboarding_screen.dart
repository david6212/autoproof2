import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/constants/app_strings.dart';
import '../../providers/onboarding_seen_provider.dart';
import '../../widgets/car_art.dart';
import '../../widgets/consent_note.dart';
import '../../widgets/onboarding_art.dart';
import '../../widgets/plate_scan_button.dart';
import '../../widgets/primary_button_widget.dart';
import '../../../core/theme/app_text.dart';

class _Slide {
  const _Slide(this.title, this.body);
  final String title;
  final String body;
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  // The picture for each is [OnboardingArt], drawn from the slide's index.
  static final _slides = [
    _Slide(
      AppStrings.onboard1Title,
      // The camera is offered only where the reader exists.
      PlateScanButton.supported
          ? AppStrings.onboard1BodyScan
          : AppStrings.onboard1Body,
    ),
    const _Slide(AppStrings.onboard2Title, AppStrings.onboard2Body),
    const _Slide(AppStrings.onboard3Title, AppStrings.onboard3Body),
  ];

  bool get _isLast => _page == _slides.length - 1;

  void _next() {
    if (_isLast) {
      // Into the app, not to a sign-in form: the first slide has just said
      // that checking a car needs no account.
      OnboardingSeen.mark();
      context.go('/home');
    } else {
      _controller.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              // On the last slide there is nothing left to skip. The space
              // stays, so the page does not jump.
              child: Visibility(
                visible: !_isLast,
                maintainState: true,
                maintainAnimation: true,
                maintainSize: true,
                child: TextButton(
                  // Skipping goes to the marketplace, not to the login wall.
                  // Someone who taps "דלגו" has said they want to look around,
                  // and answering that with a sign-in form is answering a
                  // different question.
                  onPressed: () {
                    OnboardingSeen.mark();
                    context.go('/home');
                  },
                  child: Text(
                    AppStrings.skip,
                    style: TextStyle(color: context.colors.textMuted),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) {
                  final s = _slides[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    // Centred when it fits, scrollable when it does not.
                    // A slide is a fixed slice of screen with a heading and a
                    // paragraph in it, and both grow with the reader's font
                    // setting — at Android's 1.5x this Column stood 302px
                    // taller than the space it had, and a Column that does not
                    // fit clips rather than shrinking. The reader who most
                    // needs the larger text was the one losing the sentence.
                    child: Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Was a single Material glyph in a rounded square —
                            // the same shape three times, telling the reader
                            // nothing the heading had not already said.
                            // The drawing on a soft green disc, so the slide
                            // has a picture area rather than a picture
                            // floating on the page.
                            Container(
                              width: 248,
                              height: 248,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: CarBackdrop.wash(context.colors),
                                ),
                                shape: BoxShape.circle,
                              ),
                              // A made-up plate and made-up figures: nothing to
                              // read out.
                              child: ExcludeSemantics(
                                child: OnboardingArt(index: i),
                              ),
                            ),
                            const SizedBox(height: 32),
                            Text(
                              s.title,
                              textAlign: TextAlign.center,
                              style: AppText.display
                                  .copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              s.body,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 16,
                                height: 1.45,
                                color: context.colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Semantics(
              label: 'עמוד ${_page + 1} מתוך ${_slides.length}',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_slides.length, (i) {
                  final active = i == _page;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color:
                          active
                              ? context.colors.tealFill
                              : context.colors.cardBorder,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  );
                }),
              ),
            ),
            // Above the button, never under it, and always the same height:
            // what is said here changes from slide to slide, and neither the
            // button nor the picture may move because of it.
            Stack(
              alignment: Alignment.center,
              children: [
                _slot(_page == 0, _disclaimer(context)),
                _slot(
                  _isLast,
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () {
                          OnboardingSeen.mark();
                          context.go('/login');
                        },
                        child: const Text(AppStrings.onboardHaveAccount),
                      ),
                      // Starting from here enters the app without passing the
                      // sign-in screen, where this line used to be met.
                      const ConsentNote(),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: PrimaryButton(
                label:
                    _isLast ? AppStrings.onboardStart : AppStrings.continueBtn,
                onPressed: _next,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Hidden but still measured, so the slot is as tall on every slide.
  Widget _slot(bool visible, Widget child) => Visibility(
    visible: visible,
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    child: child,
  );

  /// Sets expectations before the user ever sees a listing: what the app is a
  /// source of, and what it is not evidence of. On the first slide, which is
  /// the one everybody meets, including whoever skips.
  Widget _disclaimer(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    // Large text on a short phone: it scrolls inside a share of the screen
    // instead of pushing the button off it.
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.25,
      ),
      child: SingleChildScrollView(
        child: Text(
          AppStrings.entryDisclaimer,
          textAlign: TextAlign.center,
          style: context.text.caption.copyWith(height: 1.4),
        ),
      ),
    ),
  );
}
