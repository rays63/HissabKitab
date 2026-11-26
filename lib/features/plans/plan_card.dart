import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/format.dart';
import '../../data/app_store.dart';
import '../../data/plans.dart';
import '../../l10n/l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/pf.dart';
import 'plan_edit_screen.dart';
import 'plan_maturity_sheet.dart';
import 'plan_schedule_screen.dart';

/// The plan on a loan, savings or investment account: how it is going and
/// what it ends at. Shows an invitation to add one when there is none.
class PlanCard extends StatelessWidget {
  const PlanCard({super.key, required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.watch(context);
    final plan = store.planFor(bookId);
    return plan == null
        ? _AddPlan(bookId: bookId)
        : _PlanDetails(plan: plan, store: store);
  }
}

class _AddPlan extends StatelessWidget {
  const _AddPlan({required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    final l = context.l10n;
    return PfCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => PlanEditScreen(bookId: bookId))),
      child: Row(
        children: [
          PfIconTile(
            icon: LucideIcons.calendarSync,
            background: c.goldSoft,
            foreground: c.gold,
            size: 40,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.planNew, style: pfText(15, weight: w900)),
                Text(
                  l.planAddBody,
                  style: pfText(12.5, weight: w700, color: c.sub),
                ),
              ],
            ),
          ),
          Icon(LucideIcons.chevronRight, size: 20, color: c.mute),
        ],
      ),
    );
  }
}

class _PlanDetails extends StatelessWidget {
  const _PlanDetails({required this.plan, required this.store});

  final Plan plan;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    final l = context.l10n;
    final currency = store.bookById(plan.bookId)?.currency ?? 'NPR';
    final progress = store.planProgress(plan);
    final ended = plan.endedAt != null;
    final maturity = store.planMaturity(plan);
    // Green while it runs, grey when paused, gold once it is finished.
    final tone = ended
        ? c.gold
        : plan.paused
        ? c.mute
        : c.cashIn;
    final mature = store.planIsMature(plan);
    final payment = store.planPayment(plan);
    final share = plan.months > 0
        ? (progress.paid / plan.months).clamp(0.0, 1.0)
        : null;
    return PfCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PfIconTile(
                icon: planKindIcon(plan.kind),
                background: c.card2,
                foreground: tone,
                size: 38,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      planKindLabel(l, plan.kind),
                      style: pfText(15, weight: w900),
                    ),
                    Text(
                      // The loan amount and a lump sum aren't monthly
                      // figures; everything else is.
                      plan.kind == PlanKind.fixedDeposit ||
                              plan.kind == PlanKind.loanEmi
                          ? money(plan.amount, currency)
                          : '${money(plan.amount, currency)} · '
                                '${l.repeatMonthly.toLowerCase()}',
                      style: pfText(12.5, weight: w700, color: c.sub),
                    ),
                  ],
                ),
              ),
              PfIconButton(
                icon: LucideIcons.pencil,
                size: 18,
                tooltip: l.planEdit,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        PlanEditScreen(bookId: plan.bookId, existing: plan),
                  ),
                ),
              ),
            ],
          ),
          if (share != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 10,
                color: tone,
                backgroundColor: c.card2,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    // A lump sum has no instalments to count down.
                    plan.kind == PlanKind.fixedDeposit
                        ? (progress.left ?? 0) > 0
                              ? l.planMonthsLeft(progress.left!)
                              : l.planMatured
                        : l.planProgress(progress.paid, plan.months),
                    style: pfText(12.5, weight: w900),
                  ),
                ),
                Text(switch (plan.kind) {
                  // Once the term is up, the date speaks for itself.
                  _ when mature => DateFormat('d MMM y').format(plan.endsOn!),
                  // The month of the last instalment, not the one after.
                  PlanKind.loanEmi => l.planPayoff(
                    DateFormat('MMM y').format(
                      DateTime(
                        plan.startDate.year,
                        plan.startDate.month + plan.months - 1,
                      ),
                    ),
                  ),
                  // Only a deposit matures; a SIP simply ends.
                  PlanKind.recurringDeposit || PlanKind.fixedDeposit =>
                    l.planMatures(DateFormat('d MMM y').format(plan.endsOn!)),
                  _ => l.planEndsOn(DateFormat('d MMM y').format(plan.endsOn!)),
                }, style: pfText(12.5, weight: w700, color: c.sub)),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              l.planProgressOpen(progress.paid),
              style: pfText(12.5, weight: w900),
            ),
          ],
          // A missed month is a note, never an alarm.
          if (!ended && progress.skipped > 0) ...[
            const SizedBox(height: 8),
            Text(
              l.planSkipped(progress.skipped),
              style: pfText(12.5, weight: w700, color: c.sub),
            ),
          ],
          if (maturity != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  plan.maturityOverride != null
                      ? l.planMaturityBank
                      : l.planMaturityEst,
                  style: pfText(12.5, weight: w800, color: c.sub),
                ),
                const Spacer(),
                Text(
                  money(maturity.roundToDouble(), currency),
                  style: pfText(15, weight: w900, color: c.pri),
                ),
              ],
            ),
          ],
          if (plan.kind == PlanKind.loanEmi && plan.months > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  l.planEmi,
                  style: pfText(12.5, weight: w800, color: c.sub),
                ),
                const Spacer(),
                Text(
                  money(
                    emiFor(plan.amount, plan.rate, plan.months).roundToDouble(),
                    currency,
                  ),
                  style: pfText(15, weight: w900, color: c.pri),
                ),
              ],
            ),
            const SizedBox(height: 10),
            PfSmallButton(
              label: l.planSchedule,
              icon: LucideIcons.listOrdered,
              background: c.card2,
              foreground: c.ink,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PlanScheduleScreen(planId: plan.id),
                ),
              ),
            ),
          ],
          if (ended) ...[
            const SizedBox(height: 10),
            Text(
              plan.kind == PlanKind.loanEmi
                  ? l.planPaidOffNote
                  : l.planEndedNote,
              style: pfText(12.5, weight: w700, color: c.gold),
            ),
            // Clearing it makes room for the next plan on this account.
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: PfSmallButton(
                label: l.planDelete,
                icon: LucideIcons.trash2,
                background: c.card2,
                foreground: c.ink,
                onPressed: () => _confirmRemove(context),
              ),
            ),
          ] else ...[
            if (mature) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: c.goldSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.planMatureNote,
                      style: pfText(12.5, weight: w700, color: c.sub),
                    ),
                    const SizedBox(height: 10),
                    PfSmallButton(
                      label: l.planMatureRecord,
                      icon: LucideIcons.badgeCheck,
                      background: c.gold,
                      foreground: Colors.white,
                      onPressed: () => showPlanMaturitySheet(context, plan),
                    ),
                  ],
                ),
              ),
            ],
            // The monthly payment: made on the user's say-so, and it only
            // ever waits in the due list.
            if (!mature && plan.kind.isMonthly && !plan.paused) ...[
              const SizedBox(height: 10),
              if (payment == null) ...[
                Text(
                  l.planPaymentBody,
                  style: pfText(12.5, weight: w700, color: c.sub),
                ),
                const SizedBox(height: 8),
                PfSmallButton(
                  label: l.planPaymentCreate,
                  icon: LucideIcons.calendarPlus,
                  background: c.card2,
                  foreground: c.ink,
                  onPressed: () => _createPayment(context),
                ),
              ] else
                Row(
                  children: [
                    Icon(LucideIcons.calendarClock, size: 16, color: c.sub),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l.planPaymentNext(
                          DateFormat('d MMM').format(payment.nextDue),
                        ),
                        style: pfText(12.5, weight: w800, color: c.sub),
                      ),
                    ),
                    PfSmallButton(
                      label: l.planPaymentStop,
                      height: 34,
                      fontSize: 12.5,
                      background: c.card2,
                      foreground: c.sub,
                      onPressed: () async {
                        await store.removePlanPayment(plan.id);
                        if (context.mounted) {
                          showPfToast(context, l.planPaymentStopped);
                        }
                      },
                    ),
                  ],
                ),
            ],
            if (plan.paused) ...[
              const SizedBox(height: 8),
              Text(
                l.planPausedNote,
                style: pfText(12.5, weight: w700, color: c.sub),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                // Pausing a deposit whose term is up would mean nothing.
                if (!mature) ...[
                  PfSmallButton(
                    label: plan.paused ? l.planResume : l.planPause,
                    icon: plan.paused ? LucideIcons.play : LucideIcons.pause,
                    background: c.card2,
                    foreground: c.ink,
                    onPressed: () => store.setPlanPaused(plan.id, !plan.paused),
                  ),
                  const SizedBox(width: 8),
                ],
                PfSmallButton(
                  label: l.planEnd,
                  icon: LucideIcons.flag,
                  background: c.card2,
                  foreground: c.ink,
                  onPressed: () => _confirmEnd(context),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final l = context.l10n;
    final c = context.pf;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.planDelete, style: pfText(19, weight: w900)),
        content: Text(
          l.planRemoveConfirm,
          style: pfText(14, weight: w600, color: c.sub),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel, style: pfText(14, color: c.sub)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              l.planDelete,
              style: pfText(14, weight: w900, color: c.cashOut),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await store.deletePlan(plan.id);
    if (context.mounted) showPfToast(context, l.planDeleted);
  }

  Future<void> _createPayment(BuildContext context) async {
    final l = context.l10n;
    if (plan.fromBookId == null) {
      showPfToast(context, l.planPaymentNoFrom);
      return;
    }
    await store.createPlanPayment(plan);
    if (context.mounted) showPfToast(context, l.planPaymentMade);
  }

  Future<void> _confirmEnd(BuildContext context) async {
    final l = context.l10n;
    final c = context.pf;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.planEnd, style: pfText(19, weight: w900)),
        content: Text(
          l.planEndConfirm,
          style: pfText(14, weight: w600, color: c.sub),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel, style: pfText(14, color: c.sub)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              l.planEnd,
              style: pfText(14, weight: w900, color: c.cashOut),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await store.endPlan(plan.id);
    if (context.mounted) showPfToast(context, l.planEnded);
  }
}
