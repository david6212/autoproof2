import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/chat_dates.dart';
import '../../core/utils/meeting_dates.dart';
import '../../data/models/car_meeting.dart';
import '../../data/models/chat_model.dart';
import '../providers/meeting_provider.dart';
import 'icon_tile.dart';

Future<void> _run(BuildContext context, Future<void> Function() act) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await act();
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        // A refusal means the other side moved, the car was sold or the chat
        // was blocked. The card on screen is live and shows which.
        content: Text(e is FirebaseException && e.code == 'permission-denied'
            ? 'אי אפשר לעדכן את הפגישה. ייתכן שהמועד השתנה או שהרכב כבר לא למכירה.'
            : 'הפגישה לא עודכנה. נסו שוב.'),
      ));
  }
}

/// Opens the day and hour picker, and proposes what was picked.
Future<void> proposeMeeting(
    BuildContext context, WidgetRef ref, ChatModel chat) async {
  final actions = ref.read(meetingActionsProvider);
  final at = await showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const MeetingSheet(),
  );
  if (at == null || !context.mounted) return;
  await _run(context, () => actions.propose(chat, at));
}

/// What was set between the two, pinned above the conversation.
///
/// Nothing at all while there is no meeting: the calendar button beside the
/// text field is the way in.
class MeetingCard extends ConsumerWidget {
  const MeetingCard({
    super.key,
    required this.chat,
    required this.me,
    required this.blocked,
  });

  final ChatModel chat;
  final String me;

  /// Nothing new can be set, but what was set can still be called off.
  final bool blocked;

  Future<void> _confirmCancel(
      BuildContext context, WidgetRef ref, CarMeeting m, bool past) async {
    final actions = ref.read(meetingActionsProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(past ? 'לא נפגשתם?' : 'לבטל את הפגישה?'),
        content: Text(past
            ? 'הפגישה לא תיספר במודעה, והצד השני יקבל על זה הודעה.'
            : 'הצד השני יקבל הודעה, והפגישה לא תיספר במודעה. אפשר לקבוע '
                'מועד אחר.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('חזרה'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(past ? 'לא נפגשנו' : 'ביטול הפגישה'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(context, () => actions.cancel(chat, m));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(chatMeetingProvider(chat.id)).valueOrNull;
    if (m == null || m.status == MeetingStatus.cancelled) {
      return const SizedBox.shrink();
    }
    final actions = ref.read(meetingActionsProvider);
    final past = m.isPast(DateTime.now());
    final agreed = m.status == MeetingStatus.agreed;
    final isBuyer = me == chat.buyerId;
    // A proposal nobody answered in time is over. A past meeting is the
    // buyer's to correct, so the seller has nothing left to do with it.
    if (past && (!agreed || !isBuyer)) return const SizedBox.shrink();

    final mine = m.proposedBy == me;
    final (title, note) = switch ((agreed, past, mine)) {
      (true, true, _) => ('הייתה לכם פגישה', 'היא נספרת במודעה, בלי שמות.'),
      (true, false, _) => (
          'נקבעה פגישה לראות את הרכב',
          'היא נספרת במודעה, בלי שמות. אם תבוטל, היא לא תיספר.'
        ),
      (false, _, true) => ('הצעתם להיפגש', 'מחכים לתשובה מהצד השני.'),
      _ => ('הצעה להיפגש ולראות את הרכב', null),
    };

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
          AppSpace.lg, AppSpace.sm, AppSpace.lg, 0),
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: context.colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(
                icon: agreed
                    ? Icons.event_available_rounded
                    : Icons.calendar_month_outlined,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.caption),
                    Text(
                      MeetingDates.full(m.at),
                      style: AppText.subtitle
                          .copyWith(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(note, style: context.text.caption),
          ],
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              if (agreed)
                _Quiet(
                  label: past ? 'לא נפגשנו' : 'ביטול הפגישה',
                  onPressed: () => _confirmCancel(context, ref, m, past),
                )
              else ...[
                if (!mine && !blocked)
                  FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44)),
                    onPressed: () =>
                        _run(context, () => actions.agree(chat, m)),
                    child: const Text('מתאים לי'),
                  ),
                if (!blocked)
                  _Quiet(
                    label: 'מועד אחר',
                    onPressed: () => proposeMeeting(context, ref, chat),
                  ),
                _Quiet(
                  label: mine ? 'ביטול ההצעה' : 'לא מתאים',
                  onPressed: () => _run(context, () => actions.cancel(chat, m)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
        onPressed: onPressed,
        child: Text(label),
      );
}

/// The way in, beside the text field. Hidden once a meeting is agreed: one
/// buyer is one meeting, and the card above is where it is changed.
class MeetingButton extends ConsumerWidget {
  const MeetingButton({super.key, required this.chat});
  final ChatModel chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(meetingsEnabledProvider)) return const SizedBox.shrink();
    final m = ref.watch(chatMeetingProvider(chat.id)).valueOrNull;
    if (m?.status == MeetingStatus.agreed) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'קביעת פגישה לראות את הרכב',
      style: IconButton.styleFrom(
        foregroundColor: context.colors.tealText2,
        fixedSize: const Size(48, 48),
      ),
      icon: const Icon(Icons.calendar_month_outlined),
      onPressed: () => proposeMeeting(context, ref, chat),
    );
  }
}

/// A day and an hour, two taps for the usual case.
class MeetingSheet extends StatefulWidget {
  const MeetingSheet({super.key, this.now});

  /// Fixed in tests.
  final DateTime? now;

  @override
  State<MeetingSheet> createState() => _MeetingSheetState();
}

class _MeetingSheetState extends State<MeetingSheet> {
  static const _hours = [9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20];

  late final DateTime _now = widget.now ?? DateTime.now();
  DateTime? _day;
  TimeOfDay? _time;

  List<DateTime> get _days =>
      [for (var i = 0; i < 7; i++) DateTime(_now.year, _now.month, _now.day + i)];

  DateTime? get _at {
    final d = _day, t = _time;
    return d == null || t == null
        ? null
        : DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  bool _isAhead(TimeOfDay t) {
    final d = _day ?? _days[1];
    return DateTime(d.year, d.month, d.day, t.hour, t.minute).isAfter(_now);
  }

  void _pickDay(DateTime d) => setState(() {
        _day = d;
        // An hour picked for tomorrow may already have passed today.
        if (_time != null && !_isAhead(_time!)) _time = null;
      });

  Future<void> _otherDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? _days[1],
      firstDate: _days.first,
      // One day inside the ceiling `firestore.rules` puts on it.
      lastDate: DateTime(_now.year, _now.month, _now.day + 58),
    );
    if (picked != null && mounted) _pickDay(picked);
  }

  Future<void> _otherHour() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 17, minute: 30),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null && mounted) setState(() => _time = picked);
  }

  Widget _chip(String label, bool on, VoidCallback pick) => ChoiceChip(
        label: Text(label),
        selected: on,
        onSelected: (_) => pick(),
      );

  @override
  Widget build(BuildContext context) {
    final at = _at;
    final ahead = at != null && at.isAfter(_now);
    final listedDay = _days.any((d) => _day != null && ChatDates.sameDay(d, _day!));
    final listedHour =
        _time != null && _time!.minute == 0 && _hours.contains(_time!.hour);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('מתי נוח לכם להיפגש?',
              style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: AppSpace.xs),
          Text(
            'הצד השני יקבל את ההצעה בצ\'אט. הפגישה נקבעת רק אחרי שהוא מאשר.',
            style: context.text.bodySmMuted,
          ),
          const SizedBox(height: AppSpace.lg),
          const Text('יום', style: AppText.subtitle),
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              for (final d in _days)
                _chip(MeetingDates.chip(d, now: _now),
                    _day != null && ChatDates.sameDay(d, _day!), () => _pickDay(d)),
              _chip(
                _day != null && !listedDay
                    ? MeetingDates.chip(_day!, now: _now)
                    : 'תאריך אחר',
                _day != null && !listedDay,
                _otherDay,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          const Text('שעה', style: AppText.subtitle),
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              for (final h in _hours)
                if (_isAhead(TimeOfDay(hour: h, minute: 0)))
                  _chip(
                    '${h.toString().padLeft(2, '0')}:00',
                    listedHour && _time!.hour == h,
                    () => setState(() => _time = TimeOfDay(hour: h, minute: 0)),
                  ),
              _chip(
                _time != null && !listedHour
                    ? '${_time!.hour.toString().padLeft(2, '0')}:'
                        '${_time!.minute.toString().padLeft(2, '0')}'
                    : 'שעה אחרת',
                _time != null && !listedHour,
                _otherHour,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          if (at != null && !ahead)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.sm),
              child: Text('השעה הזו כבר עברה.',
                  style: AppText.bodySm
                      .copyWith(color: context.colors.errorRed)),
            ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: ahead ? () => Navigator.pop(context, at) : null,
              child: Text(ahead
                  ? 'הציעו ${MeetingDates.full(at)}'
                  : 'בחרו יום ושעה'),
            ),
          ),
        ],
      ),
    );
  }
}
