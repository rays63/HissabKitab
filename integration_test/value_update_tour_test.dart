import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:paisa_flow/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Walks an Investment account with value updates so a host script can
/// screenshot each step. Run with `-d <device>`; see tour.sh.
const _theme = String.fromEnvironment('THEME', defaultValue: 'light');

Map<String, Object?> _account(String id, String name, String type) => {
  'id': id,
  'name': name,
  'createdAt': '2026-01-01T00:00:00.000',
  'updatedAt': '2026-11-20T00:00:00.000',
  'currency': 'NPR',
  'type': type,
};

Map<String, Object?> _entry(
  String id,
  String book,
  double amount,
  String day, {
  String title = 'SIP instalment',
  String type = 'cashIn',
  String category = 'Savings',
  bool valueUpdate = false,
}) => {
  'id': id,
  'bookId': book,
  'title': title,
  'amount': amount,
  'type': type,
  'occurredAt': '${day}T10:00:00.000',
  'createdAt': '${day}T10:00:00.000',
  'updatedAt': '${day}T10:00:00.000',
  'category': category,
  'paymentMode': 'Bank transfer',
  'notes': '',
  if (valueUpdate) 'valueUpdate': true,
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('investment value updates ($_theme)', (tester) async {
    SharedPreferences.setMockInitialValues({
      'hissabkitab_data_v1': jsonEncode({
        'onboarded': true,
        'defaultCurrency': 'NPR',
        'profile': {'name': 'Aarav Shrestha', 'phone': '', 'email': ''},
        'books': [
          _account('nic', 'Personal', 'bank'),
          _account('sip', 'NIBL Sahabhagita', 'investment'),
          _account('nmb', 'NMB 50', 'investment'),
          _account('rd', 'Sanima RD', 'savings'),
          _account('loan', 'Scooter loan', 'loan'),
          _account('fd', 'Global IME FD', 'savings'),
        ],
        'transactions': [
          _entry(
            'salary',
            'nic',
            85000,
            '2026-11-01',
            title: 'Salary — November',
            category: 'Salary',
          ),
          for (final (i, day) in [
            '2026-08-05',
            '2026-09-05',
            '2026-10-05',
            '2026-11-05',
          ].indexed)
            _entry('sip$i', 'sip', 5000, day),
          // Worth more than went in.
          _entry(
            'v1',
            'sip',
            1850,
            '2026-11-20',
            category: 'Value update',
            valueUpdate: true,
          ),
          // A second account that is down, and not updated for a while.
          _entry('n1', 'nmb', 25000, '2026-09-01', title: 'Lump sum'),
          _entry(
            'v2',
            'nmb',
            1100,
            '2026-09-30',
            type: 'cashOut',
            category: 'Value update',
            valueUpdate: true,
          ),
          _entry('rd1', 'rd', 5000, '2026-09-05', title: 'RD instalment'),
          _entry('rd2', 'rd', 5000, '2026-10-05', title: 'RD instalment'),
          // A fixed deposit whose year is up, waiting to be recorded.
          _entry(
            'fd1',
            'fd',
            100000,
            '2025-11-05',
            title: 'Fixed deposit',
            category: 'Savings',
          ),
          // A loan with one instalment paid.
          _entry(
            'loan0',
            'loan',
            180000,
            '2026-09-05',
            title: 'Opening balance',
            type: 'cashOut',
            category: 'Opening balance',
          ),
          _entry('loan1', 'loan', 8473, '2026-10-05', title: 'EMI'),
        ],
        'plans': [
          {
            'id': 'pl-rd',
            'bookId': 'rd',
            'kind': 'recurringDeposit',
            'amount': 5000.0,
            'rate': 8.0,
            'months': 24,
            'startDate': '2026-09-05T00:00:00.000',
            'fromBookId': 'nic',
          },
          {
            'id': 'pl-sip',
            'bookId': 'sip',
            'kind': 'sip',
            'amount': 5000.0,
            'months': 0,
            'startDate': '2026-08-05T00:00:00.000',
            'fromBookId': 'nic',
          },
          {
            'id': 'pl-fd',
            'bookId': 'fd',
            'kind': 'fixedDeposit',
            'amount': 100000.0,
            'rate': 9.0,
            'months': 12,
            'startDate': '2025-11-05T00:00:00.000',
          },
          {
            'id': 'pl-loan',
            'bookId': 'loan',
            'kind': 'loanEmi',
            'amount': 180000.0,
            'rate': 12.0,
            'months': 24,
            'startDate': '2026-09-05T00:00:00.000',
            'fromBookId': 'nic',
          },
        ],
      }),
      'hissabkitab_theme_mode': _theme,
    });

    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      // ignore: avoid_print
      print('SHOT:${_theme}_$name');
      await tester.runAsync(() => Future.delayed(const Duration(seconds: 2)));
    }

    Future<void> tap(Finder finder) async {
      // A longer account list pushes targets off-screen; scroll to find it.
      if (finder.evaluate().isEmpty) {
        final page = find
            .byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            )
            .hitTestable();
        for (var i = 0; i < 12 && finder.evaluate().isEmpty; i++) {
          await tester.drag(page.first, const Offset(0, -260));
          await tester.pumpAndSettle();
        }
      }
      await tester.tap(finder.first);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const PaisaFlowBootstrap());
    await tester.pumpAndSettle();

    await tap(find.text('Accounts').last);
    await shot('accounts');

    await tap(find.text('NIBL Sahabhagita'));
    await shot('gain');

    await tap(find.text('Update value'));
    await tester.enterText(find.byType(TextField).first, '23000');
    await shot('sheet');
    await tap(find.text('Save'));
    await shot('after_update');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('NMB 50'));
    await shot('loss_stale');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('Insights').last);
    await shot('insights');

    // The commitments card sits further down the page.
    final page = find
        .byWidgetPredicate(
          (w) =>
              w is Scrollable &&
              axisDirectionToAxis(w.axisDirection) == Axis.vertical,
        )
        .hitTestable();
    Future<void> toCard() async {
      for (var i = 0; i < 8; i++) {
        await tester.drag(page.first, const Offset(0, -300));
        await tester.pumpAndSettle();
        if (find.text('Already committed each month').evaluate().isNotEmpty) {
          return;
        }
      }
    }

    await toCard();
    await shot('commitments');

    // One account at a time: a different income to measure against.
    Future<void> scopeTo(String account, String name) async {
      // Back to the top first, so the scope chip is what gets tapped.
      for (var i = 0; i < 8; i++) {
        await tester.drag(page.first, const Offset(0, 300));
        await tester.pumpAndSettle();
      }
      final chips = find
          .byWidgetPredicate(
            (w) =>
                w is Scrollable &&
                axisDirectionToAxis(w.axisDirection) == Axis.horizontal,
          )
          .hitTestable();
      await tester.dragUntilVisible(
        find.text(account).first,
        chips.first,
        const Offset(-200, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(account).first);
      await tester.pumpAndSettle();
      await toCard();
      await shot(name);
    }

    await scopeTo('NIBL Sahabhagita', 'commitments_high');
    await scopeTo('Scooter loan', 'commitments_noincome');
    await scopeTo('NMB 50', 'commitments_none');

    await tap(find.text('Accounts').last);
    await tap(find.text('Sanima RD'));
    await shot('plan_rd');
    await tap(find.text('Create monthly payment'));
    await shot('plan_payment');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('Global IME FD'));
    await shot('plan_mature');
    await tap(find.text('Record maturity'));
    await shot('plan_maturity_sheet');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('Scooter loan'));
    await shot('plan_loan');
    await tap(find.text('See the schedule'));
    await shot('plan_schedule');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('NMB 50'));
    await shot('plan_none');
    await tap(find.text('Add a plan'));
    await shot('plan_setup');
  });
}
