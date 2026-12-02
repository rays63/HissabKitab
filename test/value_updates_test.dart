import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/data/app_store.dart';
import 'package:paisa_flow/data/insights.dart';
import 'package:paisa_flow/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _account(String id, String type) => {
  'id': id,
  'name': id,
  'createdAt': '2026-01-01T00:00:00.000',
  'updatedAt': '2026-01-01T00:00:00.000',
  'currency': 'NPR',
  'type': type,
};

Map<String, Object?> _entry(
  String id,
  String book,
  double amount,
  String day, {
  String type = 'cashIn',
  String category = 'Salary',
}) => {
  'id': id,
  'bookId': book,
  'title': id,
  'amount': amount,
  'type': type,
  'occurredAt': '${day}T10:00:00.000',
  'createdAt': '${day}T10:00:00.000',
  'updatedAt': '${day}T10:00:00.000',
  'category': category,
  'paymentMode': 'Bank transfer',
  'notes': '',
};

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({
    'hissabkitab_data_v1': jsonEncode({
      'onboarded': true,
      'defaultCurrency': 'NPR',
      'books': [_account('NIC', 'bank'), _account('SIP', 'investment')],
      'transactions': [
        _entry('salary', 'NIC', 80000, '2026-11-01'),
        // Rs 5,000 a month into the SIP.
        _entry('sip1', 'SIP', 5000, '2026-09-05'),
        _entry('sip2', 'SIP', 5000, '2026-10-05'),
        _entry('sip3', 'SIP', 5000, '2026-11-05'),
      ],
    }),
  });
  final store = AppStore();
  await store.load();
  return store;
}

void main() {
  test('a value update records the difference, not the value', () async {
    final store = await _store();
    expect(store.balanceFor('SIP'), 15000);
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 16200,
      when: DateTime(2026, 11, 20),
    );
    final update = store.transactions.last;
    expect(update.valueUpdate, isTrue);
    expect(update.amount, 1200);
    expect(update.type, TransactionType.cashIn);
    // The account is now worth what was typed; paid-in is unchanged.
    expect(store.balanceFor('SIP'), 16200);
    expect(store.paidInFor('SIP'), 15000);
    expect(store.gainFor('SIP'), 1200);
  });

  test('a fall in value is recorded as a loss', () async {
    final store = await _store();
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 14100,
      when: DateTime(2026, 11, 20),
    );
    expect(store.transactions.last.type, TransactionType.cashOut);
    expect(store.gainFor('SIP'), -900);
    expect(store.balanceFor('SIP'), 14100);
  });

  test(
    'gain is null until the first update, and no-change saves nothing',
    () async {
      final store = await _store();
      expect(store.gainFor('SIP'), isNull);
      await store.recordValueUpdate(bookId: 'SIP', value: 15000);
      expect(store.gainFor('SIP'), isNull);
      expect(store.transactions.where((e) => e.valueUpdate), isEmpty);
    },
  );

  test('a back-dated update measures against the value on that day', () async {
    final store = await _store();
    // On 10 Oct only the first two instalments had gone in (Rs 10,000).
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 10400,
      when: DateTime(2026, 10, 10),
    );
    expect(store.transactions.last.amount, 400);
    // Later instalments still count on top.
    expect(store.balanceFor('SIP'), 15400);
    expect(store.paidInFor('SIP'), 15000);
  });

  test('updates stack, so gain is measured from everything paid in', () async {
    final store = await _store();
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 10500,
      when: DateTime(2026, 10, 10),
    );
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 16000,
      when: DateTime(2026, 11, 20),
    );
    expect(store.balanceFor('SIP'), 16000);
    expect(store.paidInFor('SIP'), 15000);
    expect(store.gainFor('SIP'), 1000);
  });

  test('a value update is neither income nor spending', () async {
    final store = await _store();
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 18000,
      when: DateTime(2026, 11, 20),
    );
    final update = store.transactions.last;
    expect(update.countsAsFlow, isFalse);

    final november = DateTime(2026, 11);
    final insights = Insights(store.transactions, now: DateTime(2026, 11, 24));
    // November holds the Rs 80,000 salary and the Rs 5,000 instalment. The
    // Rs 3,000 gain must not be added on top.
    expect(insights.flow(november).totalIn, 85000);
    expect(insights.flow(november).totalOut, 0);
    expect(insights.month(november).inflow, 85000);
    // Nor against a budget.
    expect(store.budgetSpent('currency:NPR', null, november), 0);
  });

  test('a value update survives a restart', () async {
    final store = await _store();
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 16200,
      when: DateTime(2026, 11, 20),
    );
    final reloaded = AppStore();
    await reloaded.load();
    expect(reloaded.transactions.last.valueUpdate, isTrue);
    expect(reloaded.gainFor('SIP'), 1200);
    expect(reloaded.paidInFor('SIP'), 15000);
  });

  test('a value update is neither income nor spending', () async {
    final store = await _store();
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 16200,
      when: DateTime(2026, 11, 20),
    );
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 14000,
      when: DateTime(2026, 11, 21),
    );
    // The month's income is the November instalment, not the revaluations.
    final month = Insights(
      store.transactions.where((e) => e.bookId == 'SIP').toList(),
    ).month(DateTime(2026, 11));
    expect(month.inflow, 5000);
    expect(month.outflow, 0);
    expect(month.income, 5000);
    // The balance still follows the market.
    expect(store.balanceFor('SIP'), 14000);
  });

  test('an opening balance is not income', () async {
    final store = await _store();
    final id = await store.saveBook(name: 'Cash', openingBalance: 20000);
    final month = Insights(
      store.transactions.where((e) => e.bookId == id).toList(),
    ).month(DateTime.now());
    expect(month.inflow, 20000);
    expect(month.income, 0);
  });

  test('an account untouched for 30 days is flagged as stale', () async {
    final store = await _store();
    await store.recordValueUpdate(
      bookId: 'SIP',
      value: 16200,
      when: DateTime(2026, 10, 1),
    );
    expect(store.staleValueDays('SIP', now: DateTime(2026, 10, 20)), isNull);
    expect(store.staleValueDays('SIP', now: DateTime(2026, 11, 5)), 35);
    // Never updated: nothing to nag about yet.
    expect(store.staleValueDays('NIC', now: DateTime(2026, 11, 5)), isNull);
  });
}
