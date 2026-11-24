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

    await tap(find.text('Accounts').last);
    await tap(find.text('Sanima RD'));
    await shot('plan_rd');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.text('Scooter loan'));
    await shot('plan_none');
    await tap(find.text('Add a plan'));
    await shot('plan_setup');
  });
}
