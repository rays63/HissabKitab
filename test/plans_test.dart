import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/data/app_store.dart';
import 'package:paisa_flow/data/models.dart';
import 'package:paisa_flow/data/plans.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _account(String id, String type) => {
  'id': id,
  'name': id,
  'createdAt': '2026-01-01T00:00:00.000',
  'updatedAt': '2026-01-01T00:00:00.000',
  'currency': 'NPR',
  'type': type,
};

Map<String, Object?> _payment(String id, String book, String day) => {
  'id': id,
  'bookId': book,
  'title': 'Instalment',
  'amount': 5000.0,
  'type': 'cashIn',
  'occurredAt': '${day}T10:00:00.000',
  'createdAt': '${day}T10:00:00.000',
  'updatedAt': '${day}T10:00:00.000',
  'category': 'Savings',
  'paymentMode': 'Bank transfer',
  'notes': '',
};

Future<AppStore> _store({List<Map<String, Object?>> entries = const []}) async {
  SharedPreferences.setMockInitialValues({
    'hissabkitab_data_v1': jsonEncode({
      'onboarded': true,
      'defaultCurrency': 'NPR',
      'books': [
        _account('NIC', 'bank'),
        _account('RD', 'savings'),
        _account('SIP', 'investment'),
      ],
      'transactions': entries,
    }),
  });
  final store = AppStore();
  await store.load();
  return store;
}

Plan _plan({
  PlanKind kind = PlanKind.recurringDeposit,
  double amount = 5000,
  double rate = 8,
  int months = 24,
  String book = 'RD',
}) => Plan(
  id: 'pl1',
  bookId: book,
  kind: kind,
  amount: amount,
  rate: rate,
  months: months,
  startDate: DateTime(2026, 9, 5),
  fromBookId: 'NIC',
);

void main() {
  group('maturity maths', () {
    test('a recurring deposit beats what was paid in', () {
      // 24 × Rs 5,000 = Rs 1,20,000 paid in.
      final maturity = rdMaturity(5000, 8, 24);
      expect(maturity, greaterThan(120000));
      // Roughly a tenth of a year's interest on the average balance.
      expect(maturity, closeTo(130000, 2000));
    });

    test('a fixed deposit compounds quarterly', () {
      // Rs 1,00,000 at 8% for a year: (1 + 8/400)^4 = 1.0824.
      expect(fdMaturity(100000, 8, 12), closeTo(108243.2, 1));
      // No rate, no growth.
      expect(fdMaturity(100000, 0, 12), 100000);
    });

    test('with no interest an RD is just the instalments', () {
      expect(rdMaturity(5000, 0, 24), 120000);
    });

    test('the bank\'s own figure replaces the estimate', () async {
      final store = await _store();
      final plan = _plan();
      expect(store.planMaturity(plan), closeTo(rdMaturity(5000, 8, 24), .01));
      expect(
        store.planMaturity(plan.copyWith(maturityOverride: 131500)),
        131500,
      );
    });

    test('a SIP never projects a maturity', () async {
      final store = await _store();
      expect(
        store.planMaturity(_plan(kind: PlanKind.sip, book: 'SIP')),
        isNull,
      );
    });
  });

  group('progress', () {
    test('counts what was paid against what was due', () async {
      final store = await _store(
        entries: [
          _payment('p1', 'RD', '2026-09-05'),
          _payment('p2', 'RD', '2026-10-05'),
          // November missed.
          _payment('p3', 'RD', '2026-12-05'),
        ],
      );
      final progress = store.planProgress(_plan(), now: DateTime(2026, 12, 20));
      expect(progress.paid, 3);
      expect(progress.due, 4); // Sep, Oct, Nov, Dec
      expect(progress.skipped, 1);
      expect(progress.left, 21);
    });

    test('a payment due today is not already skipped', () async {
      final store = await _store();
      // The plan starts today and nothing has been paid yet.
      final progress = store.planProgress(_plan(), now: DateTime(2026, 9, 5));
      expect(progress.due, 0);
      expect(progress.skipped, 0);
      // Tomorrow it is late.
      expect(store.planProgress(_plan(), now: DateTime(2026, 9, 6)).due, 1);
    });

    test('a payment made earlier the same day counts', () async {
      // The plan was set up in the evening; the payment went out at 10am.
      final store = await _store(entries: [_payment('p1', 'RD', '2026-09-05')]);
      final evening = Plan(
        id: 'pl1',
        bookId: 'RD',
        kind: PlanKind.recurringDeposit,
        amount: 5000,
        rate: 8,
        months: 24,
        startDate: DateTime(2026, 9, 5, 21, 30),
        fromBookId: 'NIC',
      );
      expect(
        store.planProgress(evening, now: DateTime(2026, 9, 5, 22)).paid,
        1,
      );
    });

    test('nothing is overdue before the first payment date', () async {
      final store = await _store();
      final progress = store.planProgress(_plan(), now: DateTime(2026, 9, 1));
      expect(progress.due, 0);
      expect(progress.skipped, 0);
    });

    test('a fixed deposit counts time, not instalments', () async {
      final store = await _store();
      final fd = _plan(kind: PlanKind.fixedDeposit, amount: 100000, months: 12);
      // Six months in: half way, and nothing can be skipped.
      final half = store.planProgress(fd, now: DateTime(2027, 3, 5));
      expect(half.paid, 6);
      expect(half.skipped, 0);
      expect(half.left, 6);
      // It never runs past its term.
      expect(store.planProgress(fd, now: DateTime(2030, 1, 1)).left, 0);
    });

    test('a plan with no end has no months left', () async {
      final store = await _store();
      final progress = store.planProgress(
        _plan(kind: PlanKind.sip, months: 0, book: 'SIP'),
        now: DateTime(2026, 11, 20),
      );
      expect(progress.left, isNull);
    });

    test('value updates are not payments', () async {
      final store = await _store(
        entries: [_payment('p1', 'SIP', '2026-09-05')],
      );
      await store.recordValueUpdate(
        bookId: 'SIP',
        value: 7000,
        when: DateTime(2026, 10, 1),
      );
      final progress = store.planProgress(
        _plan(kind: PlanKind.sip, book: 'SIP'),
        now: DateTime(2026, 10, 20),
      );
      expect(progress.paid, 1);
    });
  });

  group('saving', () {
    test('a plan is saved, paused and survives a restart', () async {
      final store = await _store();
      await store.savePlan(_plan());
      expect(store.planFor('RD')!.kind, PlanKind.recurringDeposit);
      await store.setPlanPaused('pl1', true);

      final reloaded = AppStore();
      await reloaded.load();
      final plan = reloaded.planFor('RD')!;
      expect(plan.paused, isTrue);
      expect(plan.isActive, isFalse);
      expect(plan.amount, 5000);
      expect(plan.months, 24);
      expect(plan.startDate, DateTime(2026, 9, 5));
      expect(plan.endsOn, DateTime(2028, 9, 5));
    });

    test('ending a plan keeps it but stops its payments', () async {
      final store = await _store();
      await store.savePlan(_plan());
      await store.endPlan('pl1', at: DateTime(2026, 12, 1));
      final plan = store.planFor('RD')!;
      expect(plan.endedAt, DateTime(2026, 12, 1));
      expect(plan.isActive, isFalse);
      expect(plan.recurringId, isNull);
    });

    test('deleting removes it', () async {
      final store = await _store();
      await store.savePlan(_plan());
      await store.deletePlan('pl1');
      expect(store.planFor('RD'), isNull);
    });
  });

  group('the monthly payment', () {
    test('is a transfer that waits in the due list', () async {
      final store = await _store();
      await store.savePlan(_plan());
      await store.createPlanPayment(
        store.planFor('RD')!,
        now: DateTime(2026, 11, 20),
      );
      final plan = store.planFor('RD')!;
      final payment = store.planPayment(plan)!;
      expect(plan.recurringId, payment.id);
      expect(payment.bookId, 'NIC');
      expect(payment.toBookId, 'RD');
      expect(payment.amount, 5000);
      expect(payment.anchorDay, 5);
      // The 5th of November has gone, so the next one is in December.
      expect(payment.nextDue.month, 12);
      expect(payment.nextDue.day, 5);
      // Nothing is recorded until the user confirms it.
      expect(store.transactions, isEmpty);
      expect(store.dueEntries(now: DateTime(2026, 12, 6)).length, 1);
    });

    test('a loan pays its instalment, not the loan amount', () async {
      final store = await _store();
      final loan = _plan(
        kind: PlanKind.loanEmi,
        amount: 180000,
        rate: 12,
        months: 24,
      );
      await store.savePlan(loan);
      await store.createPlanPayment(loan, now: DateTime(2026, 9, 1));
      expect(store.planPayment(store.planFor('RD')!)!.amount, closeTo(8473, 1));
    });

    test(
      'pausing takes it out of the due list, resuming puts it back',
      () async {
        final store = await _store();
        await store.savePlan(_plan());
        await store.createPlanPayment(
          store.planFor('RD')!,
          now: DateTime(2026, 11, 20),
        );
        await store.setPlanPaused('pl1', true);
        expect(store.recurring, isEmpty);
        expect(store.planFor('RD')!.recurringId, isNull);

        await store.setPlanPaused('pl1', false);
        expect(store.recurring.length, 1);
        expect(store.planFor('RD')!.recurringId, store.recurring.first.id);
      },
    );

    test('editing the plan moves the payment with it', () async {
      final store = await _store();
      await store.savePlan(_plan());
      await store.createPlanPayment(
        store.planFor('RD')!,
        now: DateTime(2026, 11, 20),
      );
      await store.savePlan(store.planFor('RD')!.copyWith(amount: 6000));
      expect(store.planPayment(store.planFor('RD')!)!.amount, 6000);
    });

    test('ending the plan stops it', () async {
      final store = await _store();
      await store.savePlan(_plan());
      await store.createPlanPayment(
        store.planFor('RD')!,
        now: DateTime(2026, 11, 20),
      );
      await store.endPlan('pl1');
      expect(store.recurring, isEmpty);
    });
  });

  group('commitments', () {
    test('counts running plans and leaves paused ones out', () async {
      final store = await _store();
      await store.savePlan(_plan());
      await store.savePlan(
        Plan(
          id: 'pl2',
          bookId: 'SIP',
          kind: PlanKind.sip,
          amount: 2000,
          startDate: DateTime(2026, 9, 10),
          fromBookId: 'NIC',
        ),
      );
      var committed = store.commitments();
      expect(committed.total, 7000);
      expect(committed.items.first.monthly, 5000); // largest first
      expect(committed.paused, 0);

      await store.setPlanPaused('pl2', true);
      committed = store.commitments();
      expect(committed.total, 5000);
      expect(committed.paused, 1);
    });

    test('a fixed deposit is not a monthly commitment', () async {
      final store = await _store();
      await store.savePlan(_plan(kind: PlanKind.fixedDeposit, amount: 100000));
      expect(store.commitments().total, 0);
    });

    test('a loan commits its instalment, not the loan', () async {
      final store = await _store();
      await store.savePlan(
        _plan(kind: PlanKind.loanEmi, amount: 180000, rate: 12, months: 24),
      );
      expect(store.commitments().total, closeTo(8473, 1));
    });

    test('a repeat counts as its share of a month', () async {
      final store = await _store();
      await store.addRecurring(
        RecurringEntry(
          id: '',
          repeat: Repeat.yearly,
          nextDue: DateTime(2027, 1, 1),
          title: 'Insurance',
          type: TransactionType.cashOut,
          amount: 24000,
          category: 'Health',
          paymentMode: 'Bank transfer',
          bookId: 'NIC',
        ),
      );
      final committed = store.commitments();
      expect(committed.total, 2000);
      expect(committed.items.single.isShare, isTrue);
      expect(committed.items.single.fullAmount, 24000);
    });

    test("a plan's own payment is not counted twice", () async {
      final store = await _store();
      await store.savePlan(_plan());
      await store.createPlanPayment(
        store.planFor('RD')!,
        now: DateTime(2026, 11, 20),
      );
      final committed = store.commitments();
      expect(committed.items.length, 1);
      expect(committed.total, 5000);
    });

    test('only the accounts in view are counted', () async {
      final store = await _store();
      await store.savePlan(_plan());
      expect(store.commitments(scope: {'SIP'}).total, 0);
      // The paying account counts as being involved.
      expect(store.commitments(scope: {'NIC'}).total, 5000);
    });
  });

  group('maturity and payoff', () {
    test('a deposit is mature once its term is up', () async {
      final store = await _store();
      final plan = _plan();
      expect(store.planIsMature(plan, now: DateTime(2028, 9, 4)), isFalse);
      expect(store.planIsMature(plan, now: DateTime(2028, 9, 6)), isTrue);
      // A SIP has no term, so it never matures on its own.
      expect(
        store.planIsMature(
          _plan(kind: PlanKind.sip, months: 0, book: 'SIP'),
          now: DateTime(2030, 1, 1),
        ),
        isFalse,
      );
    });

    test('recording maturity books the interest and ends the plan', () async {
      final store = await _store(
        entries: [
          _payment('p1', 'RD', '2026-09-05'),
          _payment('p2', 'RD', '2026-10-05'),
        ],
      );
      await store.savePlan(_plan());
      await store.recordMaturity(
        store.planFor('RD')!,
        total: 10400,
        when: DateTime(2028, 9, 5),
      );
      // Rs 10,000 went in, so Rs 400 is interest.
      expect(store.balanceFor('RD'), closeTo(10400, .01));
      final interest = store.transactions.firstWhere(
        (e) => e.category == 'Interest',
      );
      expect(interest.amount, closeTo(400, .01));
      expect(store.planFor('RD')!.endedAt, DateTime(2028, 9, 5));
    });

    test('the matured total can move to another account', () async {
      final store = await _store(entries: [_payment('p1', 'RD', '2026-09-05')]);
      await store.savePlan(_plan());
      await store.recordMaturity(
        store.planFor('RD')!,
        total: 5200,
        toBookId: 'NIC',
        when: DateTime(2028, 9, 5),
      );
      expect(store.balanceFor('RD'), closeTo(0, .01));
      expect(store.balanceFor('NIC'), closeTo(5200, .01));
    });

    test('the opening balance leads the running balance', () async {
      final store = await _store();
      // The account is made today; the deposit it holds is back-dated.
      final id = await store.saveBook(name: 'FD', openingBalance: 200000);
      await store.savePlan(
        Plan(
          id: 'pl-fd',
          bookId: id,
          kind: PlanKind.fixedDeposit,
          amount: 200000,
          rate: 8,
          months: 6,
          startDate: DateTime(2026, 5, 5),
        ),
      );
      await store.recordMaturity(
        store.planFor(id)!,
        total: 208080,
        toBookId: 'NIC',
        when: DateTime(2026, 11, 5),
      );
      // The account never went negative, so no row may say it did.
      final balances = store
          .transactionsForBook(id)
          .map((e) => e.runningBalance)
          .toList();
      expect(balances.every((b) => b >= -0.01), isTrue);
      expect(balances.reduce((a, b) => a > b ? a : b), closeTo(208080, .01));
      expect(store.balanceFor(id), closeTo(0, .01));
    });

    test('a loan ends once nothing is owed', () async {
      final store = await _store();
      final loanId = await store.saveBook(
        name: 'Scooter',
        type: AccountType.loan,
        openingBalance: 4000,
      );
      final loan = store.bookById(loanId)!;
      await store.savePlan(
        Plan(
          id: 'pl-loan',
          bookId: loan.id,
          kind: PlanKind.loanEmi,
          amount: 50000,
          rate: 12,
          months: 12,
          startDate: DateTime(2026, 9, 5),
          fromBookId: 'NIC',
        ),
      );
      // Nothing paid yet: a fresh plan on an empty account stays open.
      await store.settlePlans(now: DateTime(2026, 10, 1));
      expect(store.planFor(loan.id)!.endedAt, isNull);

      await store.saveTransfer(
        fromId: 'NIC',
        toId: loan.id,
        amount: 4000,
        when: DateTime(2026, 10, 5),
      );
      await store.settlePlans(now: DateTime(2026, 10, 6));
      expect(store.planFor(loan.id)!.endedAt, isNotNull);
    });
  });
}
