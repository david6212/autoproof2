import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/constants/legal_docs.dart';
import '../../../core/constants/legal_info.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/app_card.dart';
import '../../widgets/icon_tile.dart';

/// Index of the legal documents.
///
/// Shows the documents only once [LegalInfo] names a real operator and a real
/// mailbox — see the comment there for why.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _bar(context, 'מידע משפטי'),
      body: SafeArea(
        child: LegalInfo.isPublished
            ? _Index()
            : const _PendingNotice(),
      ),
    );
  }
}

/// These pages are linked from outside — the store listing, the website — so
/// they open with nothing behind them, where the automatic back arrow is
/// simply absent and the reader is stuck.
AppBar _bar(BuildContext context, String title) => AppBar(
      leading: BackButton(onPressed: () => popOrHome(context)),
      title: Text(title),
    );

class _Index extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        Text('עודכן לאחרונה: ${LegalInfo.lastUpdated}',
            style: context.text.caption),
        const SizedBox(height: AppSpace.lg),
        for (final doc in LegalDocs.all)
          AppCard(
            margin: const EdgeInsets.only(bottom: AppSpace.md),
            onTap: () => context.push('/legal/${doc.id}'),
            child: Row(
              children: [
                IconTile(icon: _iconFor(doc.id), size: 42),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doc.title,
                          style: AppText.subtitle
                              .copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(doc.summary, style: context.text.bodySmMuted),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: context.colors.textSubtle),
              ],
            ),
          ),
        const SizedBox(height: AppSpace.sm),
        Text(
          'המסמכים נועדו להסביר בשפה ברורה מה השירות עושה ומה לא. '
          'אין בהם ייעוץ משפטי.',
          style: context.text.caption,
        ),
      ],
    );
  }
}

/// Stand-in shown while the operator's details are still blank. Deliberately
/// says what is missing rather than showing a document with holes in it.
class _PendingNotice extends StatelessWidget {
  const _PendingNotice();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HeroIcon(icon: Icons.description_outlined),
            const SizedBox(height: AppSpace.lg),
            const Text('המסמכים המשפטיים בהכנה',
                style: AppText.h3, textAlign: TextAlign.center),
            const SizedBox(height: AppSpace.sm),
            Text(
              'תנאי השימוש, מדיניות הפרטיות ושאר המסמכים ייפורסמו כאן עם '
              'השלמת פרטי המפעיל. עד אז, ההבהרות לגבי מה שהשירות בודק ומה לא '
              'מופיעות במסך "אודות".',
              style: context.text.bodySmMuted,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpace.lg),
            TextButton(
              onPressed: () => context.push('/about'),
              child: const Text('למסך אודות'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A single document.
class LegalDocScreen extends StatelessWidget {
  const LegalDocScreen({super.key, required this.docId});

  final String docId;

  @override
  Widget build(BuildContext context) {
    final doc = LegalDocs.byId(docId);

    if (doc == null || !LegalInfo.isPublished) {
      return Scaffold(
        appBar: _bar(context, 'מידע משפטי'),
        body: const SafeArea(child: _PendingNotice()),
      );
    }

    return Scaffold(
      appBar: _bar(context, doc.title),
      body: SafeArea(child: _Document(doc: doc)),
    );
  }
}

class _Document extends StatefulWidget {
  const _Document({required this.doc});
  final LegalDoc doc;

  @override
  State<_Document> createState() => _DocumentState();
}

class _DocumentState extends State<_Document> {
  late final _keys = [for (final _ in widget.doc.sections) GlobalKey()];

  void _jump(int i) {
    final target = _keys[i].currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doc;
    // A Column, not a lazy list: the contents can only jump to a section that
    // has been laid out, and these are a few screens of text.
    return SelectionArea(
      // Selectable, because the reader is told to write to an address in here.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpace.lg),
              decoration: BoxDecoration(
                color: context.colors.headerTint,
                borderRadius: BorderRadius.circular(AppRadius.xxl),
              ),
              child: Row(
                children: [
                  IconTile(icon: _iconFor(doc.id), size: 46),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(doc.summary,
                            style: AppText.body
                                .copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text('עודכן לאחרונה: ${LegalInfo.lastUpdated}',
                            style: context.text.caption),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            _Contents(sections: doc.sections, onTap: _jump),
            for (final (i, section) in doc.sections.indexed)
              _Section(key: _keys[i], section: section),
          ],
        ),
      ),
    );
  }
}

/// The way to one clause without scrolling past the other fifteen.
class _Contents extends StatelessWidget {
  const _Contents({required this.sections, required this.onTap});

  final List<LegalSection> sections;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.lg),
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          leading: const IconTile(icon: Icons.format_list_numbered),
          title: Text('תוכן העניינים',
              style: AppText.subtitle.copyWith(fontWeight: FontWeight.w800)),
          children: [
            for (final (i, s) in sections.indexed)
              InkWell(
                onTap: () => onTap(i),
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg, vertical: AppSpace.sm),
                  child: Text(s.heading,
                      style: AppText.body
                          .copyWith(color: context.colors.tealText2)),
                ),
              ),
            const SizedBox(height: AppSpace.sm),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({super.key, required this.section});

  final LegalSection section;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(section.heading,
                style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: AppSpace.sm),
          for (final p in section.paragraphs) _Paragraph(text: p),
        ],
      ),
    );
  }
}

/// Renders one paragraph. A leading `• ` becomes a hanging bullet so the
/// wrapped lines stay aligned under the text, not under the dot.
class _Paragraph extends StatelessWidget {
  const _Paragraph({required this.text});

  final String text;

  /// Looser than the interface: this is read, not scanned.
  static final _reading = AppText.body.copyWith(height: 1.6);

  @override
  Widget build(BuildContext context) {
    final isBullet = text.startsWith('• ');
    if (!isBullet) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.sm),
        child: Text(text, style: _reading),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('•',
              style: _reading.copyWith(
                  color: context.colors.tealText2,
                  fontWeight: FontWeight.w800)),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(text.substring(2), style: _reading),
          ),
        ],
      ),
    );
  }
}

/// The glyph for each document.
///
/// It lives here rather than in `LegalDocs` because the documents are text,
/// and text that carries a Material icon cannot be read by anything but a
/// Flutter screen. `tool/gen_legal.dart` renders the same documents as static
/// HTML for the site, and it can only import them because they are now plain
/// Dart.
IconData _iconFor(String id) {
  switch (id) {
    case LegalDocs.terms:
      return Icons.gavel_outlined;
    case LegalDocs.privacy:
      return Icons.lock_outline;
    case LegalDocs.cookies:
      return Icons.cookie_outlined;
    case LegalDocs.removal:
      return Icons.playlist_remove_outlined;
    case LegalDocs.complaints:
      return Icons.support_agent_outlined;
    default:
      return Icons.description_outlined;
  }
}
