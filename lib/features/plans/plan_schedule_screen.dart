import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../../data/app_store.dart';
import '../../data/plans.dart';
import '../../l10n/l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/pf.dart';

/// Every instalment of a loan plan: what goes to the balance, what goes
/// to interest, and what is left after each one.
class PlanScheduleScreen extends StatelessWidget {
  const PlanScheduleScreen({super.key, required this.planId});

  final String planId;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.watch(context);
    final c = context.pf;
    final l = context.l10n;
    final plan = store.plans.where((p) => p.id == planId).firstOrNull;
    if (plan == null) return const Scaffold();
    final currency = store.bookById(plan.bookId)?.currency ?? 'NPR';
    final schedule = emiSchedule(plan.amount, plan.rate, plan.months);
    final interest = schedule.fold<double>(0, (sum, m) => sum + m.interest);
    final paid = store.planProgress(plan).paid;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: pagePadding,
          children: [
            PfHeader(
              title: l.planScheduleTitle,
              subtitle: store.bookById(plan.bookId)?.name,
            ),
            const SizedBox(height: 14),
            PfCard(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                children: [
                  _Line(
                    label: l.planEmi,
                    value: money(
                      store.planPaymentAmount(plan).roundToDouble(),
                      currency,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _Line(
                    label: l.emiTotalInterest,
                    value: money(interest.roundToDouble(), currency),
                  ),
                  const SizedBox(height: 8),
                  _Line(
                    label: l.emiTotalPayable,
                    value: money(
                      (plan.amount + interest).roundToDouble(),
                      currency,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PfCard(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Column(
                children: [
                  _Row(
                    cells: [
                      l.emiMonth,
                      l.emiPrincipalCol,
                      l.emiInterestCol,
                      l.emiBalanceCol,
                    ],
                    header: true,
                  ),
                  for (final month in schedule)
                    _Row(
                      // The months already paid are the ones behind us.
                      done: month.month <= paid,
                      cells: [
                        DateFormat('MMM yy').format(
                          DateTime(
                            plan.startDate.year,
                            plan.startDate.month + month.month - 1,
                            1,
                          ),
                        ),
                        money(month.principal.roundToDouble(), currency),
                        money(month.interest.roundToDouble(), currency),
                        money(month.balance.roundToDouble(), currency),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l.emiNote,
              style: pfText(12, weight: w700, color: c.sub),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return Row(
      children: [
        Text(
          label,
          style: pfText(12.5, weight: w800, color: c.sub),
        ),
        const Spacer(),
        Text(
          value,
          style: pfText(15, weight: w900, color: c.pri),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.cells, this.header = false, this.done = false});

  final List<String> cells;
  final bool header;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: i == 0 ? 3 : 4,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: i == 0
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: Text(
                  cells[i],
                  style: header
                      ? pfText(
                          10.5,
                          weight: w900,
                          color: c.sub,
                          letterSpacing: .4,
                        )
                      : pfText(
                          12.5,
                          weight: w800,
                          color: done ? c.mute : c.ink,
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
