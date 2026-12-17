import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/expense.dart';

/// The owner's private running-cost ledger for a vehicle.
///
/// Unlike [ServiceRepository] this one has a full set of methods, on purpose.
/// Expenses are the owner's own budget, not evidence for anyone else, so
/// fixing a mistyped refuel should be one tap and not a correction record.
/// Nothing here is ever exposed to a buyer.
class ExpenseRepository {
  ExpenseRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _expenses(String vehicleId) =>
      _db.collection('vehicles').doc(vehicleId).collection('expenses');

  /// The ledger, newest first.
  Stream<List<Expense>> watchExpenses(String vehicleId) =>
      _expenses(vehicleId).snapshots().map((snap) {
        final list = [
          for (final d in snap.docs) Expense.fromFirestore(d.data(), d.id),
        ];
        list.sort((a, b) => b.date.compareTo(a.date));
        return list;
      });

  Future<String> addExpense(String vehicleId, Expense expense) async {
    final ref = await _expenses(vehicleId).add(expense.toFirestore());
    return ref.id;
  }

  Future<void> updateExpense(String vehicleId, Expense expense) =>
      _expenses(vehicleId).doc(expense.id).update(expense.toFirestore());

  Future<void> deleteExpense(String vehicleId, String expenseId) =>
      _expenses(vehicleId).doc(expenseId).delete();

  /// Spending in a given calendar month — what "כמה יצא לי החודש על תדלוק"
  /// actually asks for.
  static List<Expense> inMonth(List<Expense> all, int year, int month) => [
        for (final e in all)
          if (e.date.year == year && e.date.month == month) e,
      ];

  /// Litres per 100 km, over the stretches that were fully written down.
  ///
  /// A stretch runs from one odometer reading to the next, and burns the
  /// litres put in after the first. A refuel with no odometer still counts its
  /// litres; a refuel with no litres makes the stretch around it unknowable,
  /// so that stretch is dropped rather than read as a car that drove for free.
  ///
  /// Null when no stretch is complete. Partial fills make this an estimate,
  /// which is why the UI labels it one.
  static double? consumptionPer100Km(List<Expense> all) {
    final fills = [
      for (final e in all)
        if (e.type == ExpenseType.fuel) e,
    ]..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : (a.km ?? 0).compareTo(b.km ?? 0);
      });

    int? from;
    var pending = 0.0, litres = 0.0;
    var distance = 0;
    for (final f in fills) {
      final l = f.litres, km = f.km;
      if (l == null || l <= 0) {
        from = km;
        pending = 0;
        continue;
      }
      pending += l;
      if (km == null) continue;
      if (from != null && km > from) {
        distance += km - from;
        litres += pending;
      }
      from = km;
      pending = 0;
    }
    return distance == 0 ? null : litres / distance * 100;
  }
}
