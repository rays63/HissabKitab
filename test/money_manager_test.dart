import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/data/app_store.dart';
import 'package:paisa_flow/data/models.dart';
import 'package:paisa_flow/data/money_manager_reader.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

/// Builds a backup shaped like Money Manager's own, so the reader can be
/// tested without a real export. [style] switches the column spellings
/// between the ones that app has used.
List<int> _backup({String style = 'uid', bool zipped = false}) {
  final path =
      '${Directory.systemTemp.path}/mm_test_'
      '${DateTime.now().microsecondsSinceEpoch}.db';
  final db = sqlite3.open(path);
  if (style == 'uid') {
    db
      ..execute('CREATE TABLE ASSETS (uid TEXT, nic TEXT, groupName TEXT)')
      ..execute('CREATE TABLE ZCATEGORY (uid TEXT, name TEXT, pUid TEXT)')
      ..execute(
        'CREATE TABLE INOUTCOME (uid TEXT, ZDATE TEXT, ZMONEY REAL, '
        'ZCONTENT TEXT, DO_TYPE INTEGER, assetUid TEXT, toAssetUid TEXT, '
        'categoryUid TEXT)',
      )
      ..execute(
        "INSERT INTO ASSETS VALUES ('a1', 'Nabil Bank', 'Bank'), "
        "('a2', 'Wallet', 'Cash')",
      )
      ..execute(
        "INSERT INTO ZCATEGORY VALUES ('c1', 'Food', ''), "
        "('c2', 'Restaurant', 'c1'), ('c3', 'Salary', '')",
      )
      ..execute(
        "INSERT INTO INOUTCOME VALUES "
        "('1', '2026-10-01 09:30:00', 85000, 'October salary', 0, 'a1', "
        "  '', 'c3'), "
        "('2', '2026-10-02 13:05:00', 450.5, 'Momo', 1, 'a2', '', 'c2'), "
        "('3', '2026-10-03 10:00:00', 5000, 'To wallet', 3, 'a1', 'a2', '')",
      );
  } else {
    // An older spelling: epoch dates, different column names.
    db
      ..execute('CREATE TABLE accounts (_id INTEGER, name TEXT)')
      ..execute('CREATE TABLE category (_id INTEGER, name TEXT, pid INTEGER)')
      ..execute(
        'CREATE TABLE inoutcome (_id INTEGER, wdate INTEGER, money REAL, '
        'content TEXT, type INTEGER, assetId INTEGER, categoryId INTEGER)',
      )
      ..execute("INSERT INTO accounts VALUES (1, 'Cash')")
      ..execute("INSERT INTO category VALUES (7, 'Transport', 0)")
      ..execute(
        'INSERT INTO inoutcome VALUES '
        "(1, 1790000000000, 120, 'Bus fare', 1, 1, 7)",
      );
  }
  db.close();
  final bytes = File(path).readAsBytesSync();
  File(path).deleteSync();
  if (!zipped) return bytes;
  final archive = Archive()
    ..addFile(ArchiveFile('MoneyManager.db', bytes.length, bytes));
  return ZipEncoder().encode(archive)!;
}

void main() {
  test('reads accounts, categories and entries', () {
    final backup = MoneyManagerReader.read(_backup());
    expect(backup.accounts.map((a) => a.name), ['Nabil Bank', 'Wallet']);
    expect(backup.accounts.first.group, 'Bank');
    expect(backup.entries.length, 3);

    final salary = backup.entries.first;
    expect(salary.kind, MoneyManagerKind.income);
    expect(salary.amount, 85000);
    expect(salary.title, 'October salary');
    expect(salary.category, 'Salary');
    expect(salary.date, DateTime(2026, 10, 1, 9, 30));
    expect(salary.accountId, 'a1');
  });

  test('a child category becomes a subcategory', () {
    final momo = MoneyManagerReader.read(_backup()).entries[1];
    expect(momo.kind, MoneyManagerKind.expense);
    expect(momo.category, 'Food');
    expect(momo.subcategory, 'Restaurant');
    expect(momo.amount, 450.5);
  });

  test('a transfer keeps both sides', () {
    final move = MoneyManagerReader.read(_backup()).entries[2];
    expect(move.kind, MoneyManagerKind.transfer);
    expect(move.accountId, 'a1');
    expect(move.toAccountId, 'a2');
  });

  test('older column spellings and epoch dates are read too', () {
    final backup = MoneyManagerReader.read(_backup(style: 'old'));
    expect(backup.accounts.single.name, 'Cash');
    final fare = backup.entries.single;
    expect(fare.kind, MoneyManagerKind.expense);
    expect(fare.amount, 120);
    expect(fare.category, 'Transport');
    expect(fare.date.year, 2026);
  });

  test('a zipped backup is unwrapped', () {
    final backup = MoneyManagerReader.read(_backup(zipped: true));
    expect(backup.entries.length, 3);
  });

  group('refusing what it cannot read', () {
    test('a file that is not a database', () {
      expect(
        () => MoneyManagerReader.read('not a backup'.codeUnits),
        throwsA(isA<MoneyManagerException>()),
      );
    });

    test('a database from some other app', () {
      final path =
          '${Directory.systemTemp.path}/other_'
          '${DateTime.now().microsecondsSinceEpoch}.db';
      final db = sqlite3.open(path)
        ..execute('CREATE TABLE notes (id INTEGER, body TEXT)');
      db.close();
      final bytes = File(path).readAsBytesSync();
      File(path).deleteSync();
      expect(
        () => MoneyManagerReader.read(bytes),
        throwsA(isA<MoneyManagerException>()),
      );
    });
  });

  group('bringing it in', () {
    Future<AppStore> store() async {
      SharedPreferences.setMockInitialValues({});
      final store = AppStore();
      await store.load();
      return store;
    }

    test('entries land in the accounts they were mapped to', () async {
      final s = await store();
      final bank = await s.saveBook(name: 'Personal');
      final cash = await s.saveBook(name: 'Pocket');
      final backup = MoneyManagerReader.read(_backup());

      final added = await s.importMoneyManager(
        backup,
        mapping: {'a1': bank, 'a2': cash},
      );
      // Salary, momo, and the two legs of the transfer.
      expect(added, 3);
      expect(s.balanceFor(bank), 85000 - 5000);
      expect(s.balanceFor(cash), 5000 - 450.5);

      final salary = s
          .transactionsForBook(bank)
          .firstWhere((e) => e.title == 'October salary');
      expect(salary.type, TransactionType.cashIn);
      expect(salary.category, 'Salary');
      expect(salary.importSource, MoneyManagerReader.source);

      final momo = s
          .transactionsForBook(cash)
          .firstWhere((e) => e.title == 'Momo');
      expect(momo.category, 'Food');
      expect(momo.subcategory, 'Restaurant');
    });

    test('a transfer becomes one transfer, not two entries', () async {
      final s = await store();
      final bank = await s.saveBook(name: 'Personal');
      final cash = await s.saveBook(name: 'Pocket');
      await s.importMoneyManager(
        MoneyManagerReader.read(_backup()),
        mapping: {'a1': bank, 'a2': cash},
      );
      final legs = s.transactions.where((e) => e.isTransferLeg).toList();
      expect(legs.length, 2);
      expect(legs.map((e) => e.transferId).toSet().length, 1);
    });

    test('an account left unmapped is skipped, not guessed', () async {
      final s = await store();
      final bank = await s.saveBook(name: 'Personal');
      final backup = MoneyManagerReader.read(_backup());
      final preview = s.previewMoneyManager(backup, mapping: {'a1': bank});
      // The momo was in the account that was left out.
      expect(preview.skipped, 1);

      await s.importMoneyManager(backup, mapping: {'a1': bank});
      // The transfer to an account we aren't importing is money leaving.
      expect(s.balanceFor(bank), 85000 - 5000);
      expect(s.transactions.where((e) => e.isTransferLeg), isEmpty);
    });

    test('importing the same backup twice adds nothing', () async {
      final s = await store();
      final bank = await s.saveBook(name: 'Personal');
      final cash = await s.saveBook(name: 'Pocket');
      final backup = MoneyManagerReader.read(_backup());
      final mapping = {'a1': bank, 'a2': cash};
      await s.importMoneyManager(backup, mapping: mapping);
      final before = s.transactions.length;

      final again = await s.importMoneyManager(backup, mapping: mapping);
      expect(again, 0);
      expect(s.transactions.length, before);
    });
  });
}
