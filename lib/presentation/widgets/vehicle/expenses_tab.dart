import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/car_cost.dart';
import '../../../data/models/expense.dart';
import '../../../data/models/service_record.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/repositories/expense_repository.dart';
import '../../providers/vehicle_provider.dart';
import '../../screens/buyer/add_expense_screen.dart';
import '../app_card.dart';
import '../error_retry.dart';
import '../icon_tile.dart';
import '../primary_button_widget.dart';
import '../skeleton.dart';

const _months = [
  'ינואר', 'פברואר', 'מרץ', 'אפריל', 'מאי', 'יוני', //
  'יולי', 'אוגוסט', 'ספטמבר', 'אוקטובר', 'נובמבר', 'דצמבר',
];

String _monthName(DateTime m) => '${_months[m.month - 1]} ${m.year}';

(IconData, String) _look(ExpenseType? type) => switch (type) {
      null => (Icons.build_outlined, 'טיפולים ותיקונים'),
      ExpenseType.fuel => (Icons.local_gas_station_outlined, type.label),
      ExpenseType.cleaning => (Icons.local_car_wash_outlined, type.label),
      ExpenseType.parking => (Icons.local_parking, type.label),
      ExpenseType.insurance => (Icons.shield_outlined, type.label),
      ExpenseType.fees => (Icons.receipt_long_outlined, type.label),
      ExpenseType.tolls => (Icons.add_road, type.label),
      ExpenseType.other => (Icons.payments_outlined, type.label),
    };

/// What the car costs: one month or one year at a time.
class ExpensesTab extends ConsumerStatefulWidget {
  const ExpensesTab({super.key, required this.vehicle, this.today});

  final Vehicle vehicle;

  /// For tests.
  final DateTime? today;

  @override
  ConsumerState<ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends ConsumerState<ExpensesTab> {
  late final DateTime _now = widget.today ?? DateTime.now();
  late DateTime _month = DateTime(_now.year, _now.month);
  bool _yearly = false;

  Future<void> _open({Expense? existing}) => Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => AddExpenseScreen(
            vehicleId: widget.vehicle.id,
            existing: existing,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final id = widget.vehicle.id;
    final expenses = ref.watch(vehicleExpensesProvider(id));
    final services = ref.watch(vehicleServicesProvider(id));

    if (expenses.hasError && !expenses.hasValue) {
      return ErrorRetry(
        compact: true,
        message: 'לא הצלחנו לטעון את ההוצאות',
        onRetry: () => ref.invalidate(vehicleExpensesProvider(id)),
      );
    }
    // Both, or the total would jump when the second one lands.
    if (!expenses.hasValue || (!services.hasValue && !services.hasError)) {
      return const Padding(
        padding: EdgeInsets.all(AppSpace.lg),
        child: Skeleton(height: 220),
      );
    }

    final all = CarCost.all(
        expenses.requireValue, services.valueOrNull ?? const <ServiceRecord>[]);

    if (all.isEmpty && !services.hasError) return _Empty(onAdd: _open);

    final shown = _yearly
        ? CarCost.inYear(all, _month.year)
        : CarCost.inMonth(all, _month);
    final consumption =
        ExpenseRepository.consumptionPer100Km(expenses.requireValue);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _open,
        icon: const Icon(Icons.add),
        label: const Text('הוסיפו הוצאה'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            AppSpace.lg, AppSpace.lg, AppSpace.lg, 96),
        children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('חודש')),
              ButtonSegment(value: true, label: Text('שנה')),
            ],
            selected: {_yearly},
            onSelectionChanged: (s) => setState(() => _yearly = s.first),
          ),
          const SizedBox(height: AppSpace.md),
          _summary(all, shown),
          if (services.hasError && !services.hasValue) ...[
            const SizedBox(height: AppSpace.sm),
            ErrorRetry(
              compact: true,
              message: 'עלויות הטיפולים לא נטענו, והן לא כלולות בסכום',
              onRetry: () => ref.invalidate(vehicleServicesProvider(id)),
            ),
          ],
          if (consumption != null) ...[
            const SizedBox(height: AppSpace.md),
            _Consumption(litres: consumption),
          ],
          const SizedBox(height: AppSpace.xl),
          ..._list(shown),
          const SizedBox(height: AppSpace.md),
          Text(
            'ההוצאות שרשמתם כאן פרטיות ולא מוצגות לקונים. עלויות הטיפולים '
            'מגיעות מהרשומות בלשונית "טיפולים".',
            style: context.text.caption,
          ),
        ],
      ),
    );
  }

  // ---- The period and its total ----

  Widget _summary(List<CarCost> all, List<CarCost> shown) {
    final total = CarCost.total(shown);
    final thisMonth = DateTime(_now.year, _now.month);
    final first = all.isEmpty ? _now : all.last.date;

    final canGoBack = _yearly
        ? _month.year > first.year
        : _month.isAfter(DateTime(first.year, first.month));
    final canGoOn =
        _yearly ? _month.year < _now.year : _month.isBefore(thisMonth);

    void move(int by) => setState(() {
          var to = DateTime(
              _month.year + (_yearly ? by : 0), _month.month + (_yearly ? 0 : by));
          if (to.isAfter(thisMonth)) to = thisMonth;
          _month = to;
        });

    final withEntries =
        {for (final c in shown) c.date.month}.length;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // Both glyphs mirror themselves in Hebrew: this one ends up
              // pointing right, which is where the past is.
              IconButton(
                icon: const Icon(Icons.chevron_left),
                tooltip: _yearly ? 'השנה הקודמת' : 'החודש הקודם',
                onPressed: canGoBack ? () => move(-1) : null,
              ),
              Expanded(
                child: Text(
                  _yearly ? '${_month.year}' : _monthName(_month),
                  textAlign: TextAlign.center,
                  style: AppText.subtitle.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                tooltip: _yearly ? 'השנה הבאה' : 'החודש הבא',
                onPressed: canGoOn ? () => move(1) : null,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(MoneyFormatter.format(total), style: AppText.display),
          ),
          if (_yearly && withEntries > 1)
            Text(
              'ממוצע של ${MoneyFormatter.format((total / withEntries).round())} '
              'בחודש שיש בו רישום',
              textAlign: TextAlign.center,
              style: context.text.caption,
            ),
          const SizedBox(height: AppSpace.lg),
          _MonthBars(
            months: _barMonths(thisMonth),
            totalOf: (m) => CarCost.total(CarCost.inMonth(all, m)),
            selected: _yearly ? null : _month,
            last: thisMonth,
            onTap: (m) => setState(() {
              _month = m;
              _yearly = false;
            }),
          ),
          if (shown.isNotEmpty) ...[
            const Divider(height: AppSpace.xxl),
            for (final (type, amount) in CarCost.byType(shown))
              _CategoryRow(type: type, amount: amount, total: total),
          ],
        ],
      ),
    );
  }

  /// The whole year, or six months that end with now when the chosen one is
  /// among them.
  List<DateTime> _barMonths(DateTime thisMonth) {
    if (_yearly) {
      return [for (var m = 1; m <= 12; m++) DateTime(_month.year, m)];
    }
    final recent = _month
        .isAfter(DateTime(thisMonth.year, thisMonth.month - 6));
    final end = recent ? thisMonth : _month;
    return [for (var i = 5; i >= 0; i--) DateTime(end.year, end.month - i)];
  }

  // ---- The entries ----

  List<Widget> _list(List<CarCost> shown) {
    if (shown.isEmpty) {
      return [
        Text(
          _yearly
              ? 'לא נרשמו הוצאות בשנת ${_month.year}.'
              : 'לא נרשמו הוצאות ב${_monthName(_month)}.',
          style: context.text.bodyMuted,
        ),
      ];
    }
    final out = <Widget>[];
    int? month;
    for (final c in shown) {
      if (_yearly && c.date.month != month) {
        month = c.date.month;
        out.add(Padding(
          padding: EdgeInsets.only(
              top: out.isEmpty ? 0 : AppSpace.md, bottom: AppSpace.sm),
          child: Row(
            children: [
              Expanded(
                child: Text(_months[month - 1],
                    style:
                        AppText.subtitle.copyWith(fontWeight: FontWeight.w700)),
              ),
              Text(
                MoneyFormatter.format(CarCost.total(
                    shown.where((x) => x.date.month == month))),
                style: context.text.caption,
              ),
            ],
          ),
        ));
      }
      out.add(_CostRow(
        cost: c,
        onTap: c.expense != null
            ? () => _open(existing: c.expense)
            // Edited where it lives, so the history stays in one place.
            : () => DefaultTabController.maybeOf(context)?.animateTo(1),
      ));
    }
    return out;
  }
}

/// One column a month. One measure, so one colour; the chosen month is the
/// only one at full strength.
class _MonthBars extends StatelessWidget {
  const _MonthBars({
    required this.months,
    required this.totalOf,
    required this.selected,
    required this.last,
    required this.onTap,
  });

  final List<DateTime> months;
  final int Function(DateTime) totalOf;
  final DateTime? selected;
  final DateTime last;
  final void Function(DateTime) onTap;

  static const _height = 72.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final totals = [for (final m in months) totalOf(m)];
    final top = totals.fold(0, math.max);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, m) in months.indexed)
          Expanded(
            child: Semantics(
              button: !m.isAfter(last),
              selected: m == selected,
              label: '${_monthName(m)}: ${MoneyFormatter.format(totals[i])}',
              excludeSemantics: true,
              child: Tooltip(
                message: MoneyFormatter.format(totals[i]),
                excludeFromSemantics: true,
                child: InkWell(
                  onTap: m.isAfter(last) ? null : () => onTap(m),
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                  child: Column(
                    children: [
                      SizedBox(
                        height: _height,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: months.length > 6 ? 14 : 24,
                            height: totals[i] == 0
                                ? 2
                                : math.max(6, _height * totals[i] / top),
                            decoration: BoxDecoration(
                              color: totals[i] == 0
                                  ? c.cardBorder
                                  : selected == null || m == selected
                                      ? c.teal
                                      : c.teal.withValues(alpha: 0.4),
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          months.length > 6
                              ? '${m.month}'
                              : _months[m.month - 1],
                          style: context.text.micro.copyWith(
                            fontWeight:
                                m == selected ? FontWeight.w800 : null,
                            color: m == selected ? c.textPrimary : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A category is told by its icon and its name; the bar only says how much.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow(
      {required this.type, required this.amount, required this.total});

  final ExpenseType? type;
  final int amount;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (icon, label) = _look(type);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Row(
        children: [
          Icon(icon, size: 20, color: c.tealText2),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(label, style: AppText.bodySm)),
                    Text(
                      MoneyFormatter.format(amount),
                      style: AppText.bodySm
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.xs),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  child: LinearProgressIndicator(
                    value: total <= 0 ? 0 : amount / total,
                    minHeight: 4,
                    color: c.teal,
                    backgroundColor: c.cardBorder,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CostRow extends StatelessWidget {
  const _CostRow({required this.cost, required this.onTap});

  final CarCost cost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final perLitre = cost.expense?.pricePerLitre;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpace.md),
        onTap: onTap,
        child: Row(
          children: [
            IconTile(icon: _look(cost.type).$1, size: 38),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cost.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [
                      DateFormatter.format(cost.date),
                      if (perLitre != null) MoneyFormatter.perLitre(perLitre),
                      if (cost.service != null) 'מרשומת טיפול',
                    ].join(' · '),
                    style: context.text.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  MoneyFormatter.format(cost.amount),
                  style: AppText.body.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Consumption extends StatelessWidget {
  const _Consumption({required this.litres});

  final double litres;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.all(AppSpace.md),
        child: Row(
          children: [
            const IconTile(icon: Icons.local_gas_station_outlined, size: 38),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${litres.toStringAsFixed(1)} ליטר ל-100 ק"מ',
                    style: AppText.body.copyWith(fontWeight: FontWeight.w800),
                  ),
                  // Partial fills or a missed entry move the number, so it is
                  // called an estimate.
                  Text(
                    'צריכה ממוצעת משוערת, לפי תדלוקים שרשמתם עם ליטרים וק"מ.',
                    style: context.text.caption,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const HeroIcon(icon: Icons.payments_outlined),
              const SizedBox(height: AppSpace.lg),
              Text('עוד לא נרשמו הוצאות',
                  textAlign: TextAlign.center,
                  style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: AppSpace.sm),
              Text(
                'רשמו תדלוק, ניקיון או חניה, ותראו כמה הרכב עולה לכם בכל '
                'חודש. ההוצאות פרטיות ולא מוצגות לקונים.',
                textAlign: TextAlign.center,
                style: context.text.bodyMuted,
              ),
              const SizedBox(height: AppSpace.xl),
              PrimaryButton(label: 'הוסיפו הוצאה ראשונה', onPressed: onAdd),
            ],
          ),
        ),
      );
}
