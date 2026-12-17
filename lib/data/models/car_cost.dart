import 'expense.dart';
import 'service_record.dart';

/// Money that went on the car, from either of the two places it is written
/// down: the expense ledger, or the price on a service record.
///
/// The expenses tab used to add up the ledger alone, under a line promising
/// "how much the car really costs you", and left out the garage bills sitting
/// one tab over.
class CarCost {
  const CarCost.expense(Expense this.expense) : service = null;
  const CarCost.service(ServiceRecord this.service) : expense = null;

  final Expense? expense;
  final ServiceRecord? service;

  DateTime get date => expense?.date ?? service!.date;
  int get amount => expense?.amount ?? service!.cost;

  /// Null is the garage. An insurance premium is insurance wherever it was
  /// written.
  ExpenseType? get type =>
      expense?.type ??
      (service!.type == ServiceType.insurance ? ExpenseType.insurance : null);

  String get title {
    final e = expense;
    if (e != null) return e.displayTitle;
    final t = service!.title.trim();
    return t.isEmpty ? service!.type.label : t;
  }

  /// Everything, newest first. A service with no price is not a cost, and one
  /// that a correction replaced is counted once, as corrected.
  static List<CarCost> all(
      List<Expense> expenses, List<ServiceRecord> services) {
    final replaced = {for (final s in services) s.correctsServiceId};
    return [
      for (final e in expenses) CarCost.expense(e),
      for (final s in services)
        if (s.cost > 0 && !replaced.contains(s.id)) CarCost.service(s),
    ]..sort((a, b) => b.date.compareTo(a.date));
  }

  static int total(Iterable<CarCost> costs) =>
      costs.fold(0, (sum, c) => sum + c.amount);

  static List<CarCost> inMonth(List<CarCost> all, DateTime month) => [
        for (final c in all)
          if (c.date.year == month.year && c.date.month == month.month) c,
      ];

  static List<CarCost> inYear(List<CarCost> all, int year) => [
        for (final c in all)
          if (c.date.year == year) c,
      ];

  /// Totals per category, largest first.
  static List<(ExpenseType?, int)> byType(Iterable<CarCost> costs) {
    final sums = <ExpenseType?, int>{};
    for (final c in costs) {
      sums[c.type] = (sums[c.type] ?? 0) + c.amount;
    }
    return [for (final e in sums.entries) (e.key, e.value)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }
}
