import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/data/app_store.dart';
import 'package:paisa_flow/data/csv.dart';
import 'package:paisa_flow/data/import_parser.dart';
import 'package:paisa_flow/data/models.dart';
import 'package:paisa_flow/data/paisa_report_reader.dart';
import 'package:paisa_flow/data/report.dart';
import 'package:shared_preferences/shared_preferences.dart';

LedgerTransaction _entry(
  String title,
  double amount, {
  bool isIn = false,
  String category = 'Food',
  String mode = 'Cash',
  String notes = '',
  int day = 14,
  double balance = 0,
  String book = 'b',
}) {
  final when = DateTime(2026, 10, day, 12, 30);
  return LedgerTransaction(
    id: title,
    bookId: book,
    title: title,
    amount: amount,
    type: isIn ? TransactionType.cashIn : TransactionType.cashOut,
    occurredAt: when,
    createdAt: when,
    updatedAt: when,
    category: category,
    paymentMode: mode,
    notes: notes,
    goalId: null,
    runningBalance: balance,
    externalReference: '',
    statementBalance: null,
    sequence: 0,
    importSource: '',
  );
}

Report _report(List<LedgerTransaction> entries) => Report(
  book: LedgerBook(
    id: 'b',
    name: 'Personal',
    description: '',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    currency: 'NPR',
    colorValue: 0,
    type: AccountType.bank,
  ),
  entries: entries,
  type: ReportType.all,
  fields: ReportField.defaults.union({ReportField.notes}),
  rangeLabel: 'October 2026',
);

void main() {
  group('writing', () {
    test('a plain table needs no quotes', () {
      expect(
        writeCsv(
          ['Date', 'Amount'],
          [
            ['14 Oct 2026', 250],
          ],
        ),
        'Date,Amount\n14 Oct 2026,250\n',
      );
    });

    test('commas, quotes and line breaks are quoted', () {
      final csv = writeCsv(
        ['Title', 'Notes'],
        [
          ['Rice, dal', 'He said "thanks"'],
          ['Rent', 'Line one\nLine two'],
        ],
      );
      expect(csv.contains('"Rice, dal"'), isTrue);
      expect(csv.contains('"He said ""thanks"""'), isTrue);
      expect(csv.contains('"Line one\nLine two"'), isTrue);
    });

    test('numbers stay plain so a spreadsheet can add them', () {
      expect(
        writeCsv(
          ['a'],
          [
            [1200000],
          ],
        ).contains('1200000'),
        isTrue,
      );
      expect(
        writeCsv(
          ['a'],
          [
            [250.75],
          ],
        ).contains('250.75'),
        isTrue,
      );
    });
  });

  group('reading', () {
    test('what was written comes back whole', () {
      final rows = readCsv(
        writeCsv(
          ['Title', 'Notes'],
          [
            ['Rice, dal', 'He said "thanks"'],
            ['Rent', 'Line one\nLine two'],
          ],
        ),
      );
      expect(rows.first, ['Title', 'Notes']);
      expect(rows[1], ['Rice, dal', 'He said "thanks"']);
      expect(rows[2], ['Rent', 'Line one\nLine two']);
      expect(rows.length, 3);
    });

    test('tabs and semicolons are understood too', () {
      expect(readCsv('a\tb\n1\t2\n')[1], ['1', '2']);
      expect(readCsv('a;b\n1;2\n')[1], ['1', '2']);
      // A comma inside the values doesn't fool the semicolon file.
      expect(readCsv('a;b\n"1,5";2\n')[1], ['1,5', '2']);
    });

    test('a byte-order mark and CRLF line ends are ignored', () {
      final rows = readCsv('﻿Date,Amount\r\n14 Oct 2026,250\r\n');
      expect(rows.first, ['Date', 'Amount']);
      expect(rows[1], ['14 Oct 2026', '250']);
    });
  });

  group('round trip', () {
    test('an exported CSV imports back as the same entries', () {
      final entries = [
        _entry('Rice, dal and oil', 1250.50, notes: 'Said "cheap"', day: 14),
        _entry('Salary', 85000, isIn: true, category: 'Salary', day: 1),
      ];
      final table = _report(entries).table();
      final csv = writeCsv(table.headers, table.rows);

      final parsed = ImportParser.readXls(
        fileName: 'Personal_Allentries.csv',
        bookId: 'book2',
        bytes: utf8.encode(csv),
      );
      expect(parsed.source, PaisaReportReader.source);
      expect(parsed.rows.length, 2);
      // Oldest first in the file, as the balance column reads.
      final salary = parsed.rows.first;
      expect(salary.title, 'Salary');
      expect(salary.type, TransactionType.cashIn);
      expect(salary.amount, 85000);
      final groceries = parsed.rows[1];
      expect(groceries.title, 'Rice, dal and oil');
      expect(groceries.type, TransactionType.cashOut);
      expect(groceries.amount, 1250.50);
      expect(groceries.notes, 'Said "cheap"');
      expect(groceries.category, 'Food');
      expect(groceries.bookId, 'book2');
    });

    test('importing it back into the same account finds duplicates', () async {
      SharedPreferences.setMockInitialValues({});
      final store = AppStore();
      await store.load();
      final id = await store.saveBook(name: 'Personal');
      for (final entry in [
        _entry('Rice, dal and oil', 1250.50, day: 14, book: id),
        _entry(
          'Salary',
          85000,
          isIn: true,
          category: 'Salary',
          day: 1,
          book: id,
        ),
      ]) {
        await store.saveTransaction(entry);
      }
      final report = Report(
        book: store.bookById(id)!,
        entries: store.transactionsForBook(id),
        type: ReportType.all,
        fields: ReportField.defaults,
        rangeLabel: 'October 2026',
      );
      final table = report.table();

      final parsed = ImportParser.readXls(
        fileName: 'Personal_Allentries.csv',
        bookId: id,
        bytes: utf8.encode(writeCsv(table.headers, table.rows)),
      );
      final preview = store.previewStatement(id, parsed);
      // Both rows are already in the account.
      expect(preview.importable, isEmpty);
      expect(preview.duplicates.length, 2);
    });

    test('a summary export is refused, as its figures are not entries', () {
      final report = Report(
        book: _report(const []).book,
        entries: [_entry('Lunch', 300)],
        type: ReportType.category,
        fields: ReportField.defaults,
        rangeLabel: 'October 2026',
      );
      final table = report.table();
      expect(
        () => ImportParser.readXls(
          fileName: 'Personal_Categorywise.csv',
          bookId: 'b2',
          bytes: utf8.encode(writeCsv(table.headers, table.rows)),
        ),
        throwsA(isA<SummaryReportException>()),
      );
    });
  });
}
