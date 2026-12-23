import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../data/repositories/operator_inbox_repository.dart';
import 'auth_provider.dart';

final operatorInboxRepositoryProvider = Provider<OperatorInboxRepository>(
  (ref) => OperatorInboxRepository(FirebaseFirestore.instance),
);

/// Whether the signed-in account is the operator.
///
/// Matches what `firestore.rules` checks, including the verified-email part:
/// a UI that offers a control the rules will refuse is worse than no control,
/// because the failure arrives as an error rather than as an absence.
final isOperatorProvider = Provider<bool>((ref) {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return false;
  return user.emailVerified &&
      (user.email ?? '').toLowerCase() == AppConfig.operatorEmail.toLowerCase();
});

/// Every unanswered request, of every kind, oldest first.
///
/// Empty for everybody who is not the operator — the streams are never opened,
/// so no read is spent and no rule is tested.
final operatorInboxProvider = StreamProvider<List<InboxItem>>((ref) {
  if (!ref.watch(isOperatorProvider)) return Stream.value(const []);
  final repo = ref.watch(operatorInboxRepositoryProvider);

  // The escort applications queue is only watched when that feature is on.
  // Opening a stream on a collection no screen can write to would spend a
  // read to be told, every time, that nobody applied.
  return mergeInbox([
    for (final kind in InboxKind.values)
      if (kind != InboxKind.proApplication || AppConfig.escortEnabled)
        repo.watch(kind),
  ]);
});

/// One list out of several live ones, sent again whenever any of them moves.
///
/// They used to be nested with `asyncExpand`, which stops listening to the
/// outer stream while the inner one runs — and these never end. Only the
/// innermost kind was live: a correction marked "טופל" stayed on the card
/// until the app was restarted.
Stream<List<InboxItem>> mergeInbox(List<Stream<List<InboxItem>>> kinds) {
  final latest = List<List<InboxItem>?>.filled(kinds.length, null);
  final subs = <StreamSubscription<List<InboxItem>>>[];
  late final StreamController<List<InboxItem>> out;
  out = StreamController(
    onListen: () {
      for (final (i, kind) in kinds.indexed) {
        subs.add(kind.listen((items) {
          latest[i] = items;
          if (latest.any((l) => l == null)) return;
          out.add(_oldestFirst([for (final l in latest) ...l!]));
        }, onError: out.addError));
      }
    },
    onCancel: () => Future.wait([for (final s in subs) s.cancel()]),
  );
  return out.stream;
}

/// The oldest request first: it is the one closest to breaking the fourteen
/// days, which is the only ordering this list has a reason to use.
List<InboxItem> _oldestFirst(List<InboxItem> items) {
  return [...items]..sort((a, b) {
      final x = a.createdAt, y = b.createdAt;
      if (x == null || y == null) return 0;
      return x.compareTo(y);
    });
}
