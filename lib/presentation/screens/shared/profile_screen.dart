import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/repositories/account_deletion_repository.dart';
import '../../../core/theme/app_palette.dart';
import '../../providers/theme_provider.dart';
import '../../../data/models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cars_provider.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/constants/app_config.dart';
import '../../../core/utils/money_formatter.dart';
import '../../widgets/analytics_consent_gate.dart';
import '../../widgets/operator_inbox_card.dart';
import '../../widgets/app_card.dart';
import '../../widgets/guest_prompt_view.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/saved_check_icon.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/support_contact.dart';
import '../../widgets/glass.dart';
import '../../widgets/icon_tile.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(authStateProvider).valueOrNull == null;
    final userAsync = ref.watch(currentUserModelProvider);

    if (isGuest) {
      // A guest gets the sign-in prompt AND the two things that must never sit
      // behind an account: the measurement switch and the legal documents.
      //
      // The guest is precisely the person who was asked about analytics on
      // first launch — and until this was here, somebody who tapped
      // "אפשר למדוד" had no way back. GDPR Art. 7(3) requires withdrawal to
      // be as easy as consent was to give, and both stores expect a route to
      // the privacy policy from inside the app. Neither can depend on having
      // signed up.
      return Scaffold(
        appBar: AppBar(title: const Text('פרופיל')),
        // Not the bottom: the menu runs on under the shell's glass bar.
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg,
                AppSpace.xxl + navClearance(context)),
            children: [
              const SizedBox(height: AppSpace.xl),
              const GuestPromptView(
                icon: Icons.person_outline,
                title: 'הפרופיל שלכם',
                body: 'התחברו כדי לנהל מודעות, שמורים והתכתבויות.',
                fillHeight: false,
              ),
              const SizedBox(height: AppSpace.lg),
              const _GroupLabel('הגדרות'),
              const _MenuGroup(rows: [AnalyticsConsentTile(), _ThemeToggle()]),
              const _GroupLabel('מידע ועזרה'),
              _MenuGroup(rows: [
                _MenuRow(
                  icon: Icons.info_outline,
                  label: 'אודות BonnetCheck',
                  onTap: () => context.push('/about'),
                ),
                // Here too: somebody who cannot sign in is the one most likely
                // to need to write to us.
                if (SupportContact.isAvailable) const _ContactRow(),
                _MenuRow(
                  icon: Icons.gavel_outlined,
                  label: 'תנאי שימוש ופרטיות',
                  onTap: () => context.push('/legal'),
                ),
              ]),
              const _VersionLine(),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('פרופיל')),
      body: SafeArea(
        bottom: false,
        child: userAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => ErrorRetry(
            message: 'לא הצלחנו לטעון את הפרופיל',
            onRetry: () => ref.invalidate(currentUserModelProvider),
          ),
          data: (user) => _Content(user: user),
        ),
      ),
    );
  }
}

class _Content extends ConsumerWidget {
  const _Content({required this.user});
  final UserModel? user;

  /// Asks first: the row is one tap in a list people scroll with a thumb, and
  /// getting back in means a code or a Google screen.
  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('להתנתק?'),
        content: const Text('המודעה, השמורים והשיחות נשארים בחשבון, ויחכו '
            'להתחברות הבאה.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('ביטול')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('התנתקות')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    // Held before the wait: signing out rebuilds this screen for a guest, and
    // its context is gone by the time the call returns.
    final router = GoRouter.of(context);
    await ref.read(authRepositoryProvider).signOut();
    router.go('/login');
  }

  /// Deletes the account, in the app, now.
  ///
  /// It used to file a *request* into a collection no client can read, which
  /// Apple rejects outright (§5.1.1(v)) and which the product could not
  /// actually keep. What goes and what stays is listed in [_DeletionDialog]
  /// before anything happens, because a destructive action that surprises
  /// somebody is worse than no button.
  Future<void> _requestDeletion(BuildContext context) async {
    final router = GoRouter.of(context);
    final gone = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _DeletionDialog(),
    );
    if (gone == true) router.go('/login');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listing = ref.watch(myActiveListingProvider).valueOrNull;
    final saved = ref.watch(savedCarsProvider).valueOrNull;

    return ListView(
      padding: EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg,
          AppSpace.xl + navClearance(context)),
      children: [
        _IdentityCard(user: user),
        const SizedBox(height: AppSpace.md),
        // Only the operator is ever shown this. It was on the guest screen
        // alone — and an operator is by definition signed in, so the one
        // person who could answer a request never saw one.
        const OperatorInboxCard(),
        const _GroupLabel('הרכבים שלי'),
        _MenuGroup(rows: [
          // Not a car glyph any more: the garage tab took that meaning, and
          // two rows apart showing the same icon for "my listings" and "my
          // vehicle" would read as the same destination.
          if (listing != null)
            _MenuRow(
              icon: Icons.sell_outlined,
              label: 'המודעה שלי',
              detail: [
                listing.title,
                MoneyFormatter.format(listing.price),
              // The mark keeps "CX-5" and the price from joining into one
              // left-to-right run and swapping sides.
              ].join('\u200F · '),
              onTap: () => context.go('/seller'),
            )
          else ...[
            _MenuRow(
              icon: Icons.sell_outlined,
              label: 'המודעות שלי',
              onTap: () => context.go('/seller'),
            ),
            _MenuRow(
              icon: Icons.add_circle_outline,
              label: 'פרסום מודעה',
              detail: 'מתחילים במספר הרישוי',
              onTap: () => context.push('/seller/create'),
            ),
          ],
          _MenuRow(
            icon: Icons.check_rounded,
            iconWidget:
                SavedCheckIcon(size: 18, color: context.colors.tealText2),
            label: 'רכבים שמורים',
            detail: switch (saved?.length) {
              null || 0 => null,
              1 => 'רכב אחד',
              final n => '$n רכבים',
            },
            onTap: () => context.push('/saved'),
          ),
          _MenuRow(
            icon: Icons.history,
            label: 'רכבים שהיו בבעלותי',
            onTap: () => context.push('/profile/past-vehicles'),
          ),
        ]),
        const _GroupLabel('הגדרות'),
        const _MenuGroup(rows: [AnalyticsConsentTile(), _ThemeToggle()]),
        const _GroupLabel('מידע ועזרה'),
        _MenuGroup(rows: [
          _MenuRow(
            icon: Icons.info_outline,
            label: 'אודות BonnetCheck',
            onTap: () => context.push('/about'),
          ),
          if (SupportContact.isAvailable) const _ContactRow(),
          _MenuRow(
            icon: Icons.gavel_outlined,
            label: 'תנאי שימוש ופרטיות',
            onTap: () => context.push('/legal'),
          ),
        ]),
        const _GroupLabel('החשבון'),
        // Only deletion is red. Signing out was too, right beside it, which
        // gave the same alarm to the one you can undo and the one you cannot.
        _MenuGroup(rows: [
          _MenuRow(
            icon: Icons.logout,
            label: 'התנתקות',
            neutral: true,
            showChevron: false,
            onTap: () => _signOut(context, ref),
          ),
          _MenuRow(
            icon: Icons.delete_outline,
            label: 'מחיקת החשבון והמידע שלי',
            color: context.colors.errorRed,
            showChevron: false,
            onTap: () => _requestDeletion(context),
          ),
        ]),
        const _VersionLine(),
      ],
    );
  }
}

/// Whose account this is: the name, and what they sign in with.
///
/// The badge "השוואה למרשם: הושלמה" is gone from here. The comparison is of a
/// car, done when its listing was published; beside a person's name it read as
/// a check of the person, which the app never makes. It also took the place of
/// the phone number, so a seller could not see which account they were in.
class _IdentityCard extends ConsumerWidget {
  const _IdentityCard({required this.user});
  final UserModel? user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authStateProvider).valueOrNull;
    final stored = user?.name.trim() ?? '';
    // The name Google gave, when none was typed: the same order the notes and
    // the garage reviews use, so this is the name they would be signed with.
    final name =
        stored.isNotEmpty ? stored : (auth?.displayName?.trim() ?? '');
    final phone = localPhone(user?.phone ?? '');
    final contact = phone.isNotEmpty ? phone : (auth?.email ?? '');

    return AppCard(
      child: Row(
        children: [
          HeroIcon(
            size: 56,
            icon: name.isEmpty ? Icons.person_outline : null,
            child: name.isEmpty
                ? null
                : Text(
                    name.characters.first,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: context.colors.onBrand,
                    ),
                  ),
          ),
          const SizedBox(width: AppSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'עוד אין שם' : name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
                ),
                if (contact.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xxs),
                  Text(
                    contact,
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.caption,
                  ),
                ],
              ],
            ),
          ),
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => _NameDialog(initial: name),
            ),
            child: Text(name.isEmpty ? 'הוספת שם' : 'עריכה'),
          ),
        ],
      ),
    );
  }
}

/// "+972501234567" as a person writes it. Anything else is left as it came.
@visibleForTesting
String localPhone(String raw) {
  final m = RegExp(r'^\+972(\d{2})(\d{3})(\d{4})$').firstMatch(raw.trim());
  return m == null ? raw.trim() : '0${m[1]}-${m[2]}-${m[3]}';
}

/// Changing the name on the account.
///
/// The privacy policy says account details can be corrected in the app, and
/// until 12/2026 there was nowhere to do it: a name was typed once, on the way
/// to a first listing, and stayed.
class _NameDialog extends ConsumerStatefulWidget {
  const _NameDialog({required this.initial});
  final String initial;

  @override
  ConsumerState<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends ConsumerState<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);
  bool _busy = false;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await ref.read(authRepositoryProvider).updateName(_name.text.trim());
      ref.invalidate(currentUserModelProvider);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('השם שלכם'),
      scrollable: true,
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 40,
        textCapitalization: TextCapitalization.words,
        onChanged: (_) => setState(() => _failed = false),
        decoration: InputDecoration(
          hintText: 'שם פרטי, או שם מלא',
          counterText: '',
          // What [publicName] really does with it, and nothing more.
          helperText: 'השם לא מופיע במודעה או בצ\'אט. בהערות ובביקורות '
              'שתכתבו יופיעו השם הפרטי והאות הראשונה של שם המשפחה.',
          helperMaxLines: 8,
          errorText: _failed ? 'השם לא נשמר. נסו שוב.' : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('ביטול'),
        ),
        FilledButton(
          // Two letters, the same floor the publish form sets.
          onPressed: _busy || _name.text.trim().length < 2 ? null : _save,
          child: const Text('שמירה'),
        ),
      ],
    );
  }
}

enum _Deletion { asking, running, failed, needsSignIn }

/// Asks, deletes, and says how it went, without leaving the screen.
///
/// Deleting walks every record the account owns and can take a while. It used
/// to run behind a closed dialog with nothing on screen, over a profile whose
/// delete button could be pressed again; and its result came as a snackbar,
/// which is gone in four seconds even when it says there is a step left.
class _DeletionDialog extends ConsumerStatefulWidget {
  const _DeletionDialog();

  @override
  ConsumerState<_DeletionDialog> createState() => _DeletionDialogState();
}

class _DeletionDialogState extends ConsumerState<_DeletionDialog> {
  _Deletion _state = _Deletion.asking;

  Future<void> _delete() async {
    setState(() => _state = _Deletion.running);
    try {
      await ref.read(accountDeletionRepositoryProvider).deleteEverything();
      if (mounted) Navigator.pop(context, true);
    } on AccountDeletionNeedsRecentLogin {
      // Firebase refuses to delete a credential on an old sign-in. The data
      // is already gone by this point, so say exactly that rather than
      // implying nothing happened.
      if (mounted) setState(() => _state = _Deletion.needsSignIn);
    } catch (_) {
      if (mounted) setState(() => _state = _Deletion.failed);
    }
  }

  Future<void> _signInAgain() async {
    await ref.read(authRepositoryProvider).signOut();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final danger = FilledButton.styleFrom(
      backgroundColor: dangerColors(context).$1,
      foregroundColor: dangerColors(context).$2,
    );
    final cancel = TextButton(
      onPressed: () => Navigator.pop(context, false),
      child: const Text('ביטול'),
    );
    return PopScope(
      canPop: _state != _Deletion.running,
      child: AlertDialog(
        scrollable: true,
        title: const Text('מחיקת החשבון'),
        content: switch (_state) {
          // What is kept is what the privacy policy says is kept. This text
          // said the opposite of both for two months: that notes and reports
          // stay, after they had started being deleted too.
          _Deletion.asking => const Text(
              'הפעולה הזו מוחקת עכשיו, ואי אפשר לבטל אותה:\n\n'
              '• המודעה שפרסמתם, אם יש\n'
              '• תיקי הרכב שלכם וכל מה שתיעדתם בהם\n'
              '• הרכבים ששמרתם\n'
              '• הערות, ביקורות ודיווחים שכתבתם\n'
              '• החשבון עצמו\n\n'
              'מה שנשאר: שיחות, כי יש בהן צד שני; פניות ותלונות ששלחתם '
              'אלינו; ותיעוד היסטוריית מספר הרישוי, בלי השם שלכם. הפירוט '
              'המלא במדיניות הפרטיות.'),
          _Deletion.running => const Row(
              children: [
                SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                SizedBox(width: AppSpace.lg),
                Expanded(child: Text('מוחקים. אל תסגרו את האפליקציה.')),
              ],
            ),
          _Deletion.failed => const Text(
              'המחיקה לא הושלמה, וייתכן שחלק מהמידע כבר נמחק. בדקו את '
              'החיבור לרשת ונסו שוב.'),
          _Deletion.needsSignIn => const Text(
              'המידע נמחק. נשאר צעד אחד: כדי למחוק את החשבון עצמו צריך '
              'להתחבר שוב, ואז ללחוץ שוב על מחיקה.'),
        },
        actions: switch (_state) {
          _Deletion.asking => [
              cancel,
              FilledButton(
                style: danger,
                onPressed: _delete,
                child: const Text('מחקו את החשבון'),
              ),
            ],
          _Deletion.running => const [],
          _Deletion.failed => [
              cancel,
              FilledButton(
                style: danger,
                onPressed: _delete,
                child: const Text('נסו שוב'),
              ),
            ],
          _Deletion.needsSignIn => [
              FilledButton(
                onPressed: _signInAgain,
                child: const Text('התחברות מחדש'),
              ),
            ],
        },
      ),
    );
  }
}

/// Hidden until a support address exists — the same gate the legal documents
/// use. An app must never offer a way to reach somebody who cannot be reached.
class _ContactRow extends StatelessWidget {
  const _ContactRow();

  @override
  Widget build(BuildContext context) => _MenuRow(
        icon: Icons.support_agent_outlined,
        label: 'צרו קשר',
        onTap: () => SupportRow.contact(context),
      );
}

/// Menu rows as one card with hairlines between them, rather than a run of
/// full-bleed list tiles. The grouping is the information: navigation in one
/// block, the settings in another, the things you cannot undo in a third.
class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(height: 1, thickness: 1, color: context.colors.cardBorder),
            rows[i],
          ],
        ],
      ),
    );
  }
}

/// Dark mode as a plain on/off switch, like the location toggle in a phone's
/// settings.
///
/// The underlying setting still has three states — light, dark, and follow
/// the device — and the device is still the default, since someone whose
/// phone is already dark has answered this question once. A switch can only
/// show two, so while the setting is "follow the device" the switch mirrors
/// what the device is currently doing and says so underneath. Touching it is
/// what turns that into a deliberate choice, and a reset link appears to hand
/// the decision back.
class _ThemeToggle extends ConsumerWidget {
  const _ThemeToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final deviceIsDark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;

    final isDark = switch (mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => deviceIsDark,
    };

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpace.lg, AppSpace.sm, AppSpace.md, AppSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconTile(
                icon: isDark
                    ? Icons.dark_mode_outlined
                    : Icons.light_mode_outlined,
                tone: IconTileTone.neutral,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('מצב כהה',
                        style: AppText.body
                            .copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 1),
                    Text(
                      mode == ThemeMode.system
                          ? 'לפי הגדרות המכשיר'
                          : (isDark ? 'דולק' : 'כבוי'),
                      style: context.text.caption,
                    ),
                  ],
                ),
              ),
              Switch(
                value: isDark,
                onChanged: (on) => ref
                    .read(themeModeProvider.notifier)
                    .set(on ? ThemeMode.dark : ThemeMode.light),
              ),
            ],
          ),
          if (mode != ThemeMode.system)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: context.colors.tealText2,
                  textStyle: const TextStyle(fontSize: 12.5),
                ),
                icon: const Icon(Icons.brightness_auto_outlined, size: 16),
                label: const Text('חזרה להגדרות המכשיר'),
                onPressed: () =>
                    ref.read(themeModeProvider.notifier).set(ThemeMode.system),
              ),
            ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.iconWidget,
    this.showChevron = true,
    this.detail,
    this.neutral = false,
  });

  final IconData icon;

  /// Drawn instead of [icon] when the mark isn't a Material glyph.
  final Widget? iconWidget;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  /// A chevron means "this opens a page". Rows that fire an action instead —
  /// signing out, filing a deletion request — do not get one, because it would
  /// promise a screen they can back out of.
  final bool showChevron;

  /// What is behind the row right now — a second, quieter line.
  final String? detail;

  /// An action on the account rather than a place to go.
  final bool neutral;

  @override
  Widget build(BuildContext context) {
    final label_ = color ?? context.colors.textPrimary;
    final danger = color != null;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg, vertical: AppSpace.md),
        child: Row(
          children: [
            IconTile(
              icon: icon,
              tone: danger
                  ? IconTileTone.danger
                  : neutral
                      ? IconTileTone.neutral
                      : IconTileTone.brand,
              child: iconWidget,
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body.copyWith(
                          color: label_, fontWeight: FontWeight.w600)),
                  if (detail != null) ...[
                    const SizedBox(height: AppSpace.xxs),
                    Text(detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.caption),
                  ],
                ],
              ),
            ),
            if (showChevron)
              Icon(Icons.chevron_right,
                  size: 18, color: context.colors.textSubtle),
          ],
        ),
      ),
    );
  }
}

/// The build the person is actually holding.
///
/// It existed only inside the support email's footer until 25/08, and that is
/// half a version number: the first thing anyone needs when a friend says "it
/// doesn't work" is which build they have, and neither of them could see it.
/// Side-loaded copies make this worse than it would be in a store, where the
/// installed version is one tap away in Settings.
///
/// Quiet on purpose — nobody opens the profile to read this, they come looking
/// for it once.
class _VersionLine extends StatelessWidget {
  const _VersionLine();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.lg),
      child: Center(
        child: Text(
          'BonnetCheck ${AppConfig.appVersion}',
          style: context.text.micro,
        ),
      ),
    );
  }
}

/// A small heading above a menu group, so the profile reads as sections
/// rather than one long list.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(
          start: AppSpace.xs, top: AppSpace.md, bottom: AppSpace.sm),
      child: Text(text, style: context.text.captionBold),
    );
  }
}
