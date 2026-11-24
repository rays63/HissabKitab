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
                      plan.kind == PlanKind.fixedDeposit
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
                    l.planProgress(progress.paid, plan.months),
                    style: pfText(12.5, weight: w900),
                  ),
                ),
                Text(switch (plan.kind) {
                  PlanKind.loanEmi => l.planPayoff(
                    DateFormat('MMM y').format(plan.endsOn!),
                  ),
                  _ => l.planMatures(
                    DateFormat('d MMM y').format(plan.endsOn!),
                  ),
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
          ],
          if (ended) ...[
            const SizedBox(height: 10),
            Text(
              l.planEndedNote,
              style: pfText(12.5, weight: w700, color: c.gold),
            ),
          ] else ...[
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
                PfSmallButton(
                  label: plan.paused ? l.planResume : l.planPause,
                  icon: plan.paused ? LucideIcons.play : LucideIcons.pause,
                  background: c.card2,
                  foreground: c.ink,
                  onPressed: () => store.setPlanPaused(plan.id, !plan.paused),
                ),
                const SizedBox(width: 8),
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
