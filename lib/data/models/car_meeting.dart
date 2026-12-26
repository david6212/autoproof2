/// Where a meeting to see a car stands.
enum MeetingStatus { proposed, agreed, cancelled }

/// A time two people in a chat set to look at a car.
///
/// One per buyer per listing, however many times it is moved, so one buyer is
/// one meeting. `firestore.rules` holds every step to that.
class CarMeeting {
  const CarMeeting({
    required this.at,
    required this.status,
    required this.proposedBy,
    required this.by,
  });

  final DateTime at;
  final MeetingStatus status;
  final String proposedBy;

  /// Who made the last move.
  final String by;

  bool isPast(DateTime now) => !at.isAfter(now);

  /// Null for a document this version cannot read, which shows as no meeting
  /// rather than as an error in the middle of a conversation.
  static CarMeeting? fromFirestore(Map<String, dynamic>? data) {
    if (data == null) return null;
    final status = MeetingStatus.values.asNameMap()[data['status']];
    final Object? raw = data['at'];
    if (status == null || raw == null) return null;
    final DateTime at;
    try {
      at = (raw as dynamic).toDate() as DateTime;
    } catch (_) {
      return null;
    }
    return CarMeeting(
      at: at,
      status: status,
      proposedBy: data['proposedBy'] as String? ?? '',
      by: data['by'] as String? ?? '',
    );
  }
}
