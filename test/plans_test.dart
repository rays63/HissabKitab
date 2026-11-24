import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/data/app_store.dart';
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

    test('nothing is overdue before the first payment date', () async {
      final store = await _store();
      final progress = store.planProgress(_plan(), now: DateTime(2026, 9, 1));
      expect(progress.due, 0);
      expect(progress.skipped, 0);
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
}
