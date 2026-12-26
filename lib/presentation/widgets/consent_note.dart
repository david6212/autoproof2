import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';

/// The consent line: under the sign-in options, and on the last opening
/// screen, which leads into the app without passing the sign-in one.
///
/// Deliberately one plain button
/// rather than inline tappable spans: `TextSpan` needs a `TapGestureRecognizer`
/// per link, which has to be disposed, and this screen rebuilds on every
/// keystroke in the phone field.
class ConsentNote extends StatelessWidget {
  const ConsentNote({super.key});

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
