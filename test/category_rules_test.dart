import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/data/category_rules.dart';
import 'package:paisa_flow/data/description_cleaner.dart';
import 'package:paisa_flow/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _in = TransactionType.cashIn;
const _out = TransactionType.cashOut;

void main() {
  test('short keywords match whole words only, in any case', () {
    expect(suggestCategory('NEA bill payment', _out), 'Utilities');
    expect(suggestCategory('nea/2081/bill', _out), 'Utilities');
    expect(suggestCategory('NEAR GATE', _out), isNull);
    expect(suggestCategory('Khanepani', _out), 'Utilities');
    expect(suggestCategory('QR PAYMENT, CAFE DU MONDE', _out), 'Cafe');
    expect(suggestCategory('Momo house', _out), 'Food');
    expect(suggestCategory('Thakali Restaurant', _out), 'Food');
    expect(suggestCategory('Cafeteria', _out), isNull);
  });

  test('a long keyword is found inside a run-together name', () {
    // Statements squash merchant names: "PANCHESHWORSTORE", "GS PHARMA".
    expect(suggestCategory('QR PAYMENT, PANCHESHWORSTORE', _out), 'Groceries');
    expect(suggestCategory('SHREE MANAKAMANABAKERY UD', _out), 'Food');
    expect(suggestCategory('SURYA CHANDRAFARMACY', _out), 'Health');
    // ...but a hospitality business is a place to eat, not a hospital.
    expect(suggestCategory('Zenith Hospitality P', _out), 'Food');
  });

  test('what the money was for beats how it moved', () {
    expect(
      suggestCategory(
        'LoadeSewa/338133393 eSewa load',
        _out,
        rules: channelRules,
      ),
      'Wallet top-up',
    );
    expect(
      suggestCategory('CIPS//ACCOUNTFT:Raymond Maharjan/Chiya', _out),
      'Chiya',
    );
    expect(
      suggestCategory('Fund transfer for CASBA : SNOW', _out),
      'Investment',
    );
    // Nothing says what for, so the channel is all there is.
    expect(
      suggestCategory('FPY:IBFT:1416587491:5332:RA', _in, rules: channelRules),
      'Transfer',
    );
  });

  group('the shop or remark on the row', () {
    test('a QR payment is filed under the shop, not as "QR payment"', () {
      expect(merchantCategory('QR · Baithak'), 'Baithak');
      expect(merchantCategory('QR · Mega Mart Nagaun'), 'Mega Mart Nagaun');
      expect(merchantCategory('Paid for CHIYA FACTORY'), 'Chiya Factory');
      // Nothing to go on.
      expect(merchantCategory('QR payment'), isNull);
    });

    test('a typed remark beats the person on a transfer', () {
      expect(merchantCategory('IPS · Raymond Maharjan · chiya'), 'Chiya');
      expect(merchantCategory('IPS · Raymond Maharjan · Karcha'), 'Karcha');
      expect(merchantCategory('Mobile banking · Khana'), 'Khana');
      // Only the other side of the transfer is named, so nothing is.
      expect(merchantCategory('IPS · Raymond Maharjan'), isNull);
      expect(merchantCategory('Fonepay · RA'), isNull);
      expect(merchantCategory('IBFT · Nabil Bank'), isNull);
      expect(merchantCategory('Mobile banking · Nabil'), isNull);
    });

    test('references, fillers and company forms are not categories', () {
      expect(merchantCategory('QR · 9843692200'), isNull);
      expect(merchantCategory('QR · Mega Martnagaun · Remarks'), isNull);
      // The same shop cut at two lengths lands in one category.
      expect(merchantCategory('QR · Vaidya Energy PVT. L'), 'Vaidya Energy');
      expect(merchantCategory('QR · Vaidya Energy PVT.'), 'Vaidya Energy');
    });
  });

  test('salary only matches money coming in', () {
    expect(suggestCategory('SALARY FOR OCT', _in), 'Salary');
    expect(suggestCategory('SALARY ADVANCE RETURN', _out), isNull);
  });

  test('cash-out rules ignore money coming in', () {
    expect(suggestCategory('Daraz refund', _in), isNull);
    expect(suggestCategory('Daraz order', _out), 'Shopping');
    expect(suggestCategory('Ncell cashback', _in), isNull);
  });

  test('"top up" and "top-up" match topup', () {
    expect(suggestCategory('NTC top up 9841', _out), 'Cellular topup');
    expect(suggestCategory('Mobile Top-Up', _out), 'Cellular topup');
    expect(suggestCategory('TOPUP', _out), 'Cellular topup');
    expect(suggestCategory('top of the month', _out), isNull);
  });

  test('the first matching rule wins', () {
    expect(suggestCategory('Ncell top up at cafe', _out), 'Cellular topup');
    expect(suggestCategory('cafe momo', _out), 'Cafe');
    expect(suggestCategory('Baithak chiya', _out), 'Chiya');
  });

  test('imported rows get suggestions, others stay Imported', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final bookId = store.books.first.id;
    store.categories.remove('Cellular topup');
    final csv = utf8.encode(
      [
        'Date,Description,Debit,Credit,Balance',
        '2026-01-01,NTC top up,100,,900',
        '2026-01-02,QR payment,25,,875',
        '2026-01-03,Salary January,,5000,5875',
      ].join('\n'),
    );
    final preview = ImportParser.parseXlsBytes(
      store: store,
      bookId: bookId,
      bytes: csv,
    );
    expect(preview.importable.map((row) => row.category), [
      'Cellular topup',
      'Imported',
      'Salary',
    ]);

    await store.commitImport(preview);
    expect(store.categories, contains('Cellular topup'));
    expect(store.categories, isNot(contains('Imported')));
  });

  group('which categories join the picker', () {
    Future<AppStore> store() async {
      SharedPreferences.setMockInitialValues({});
      final store = AppStore();
      await store.load();
      return store;
    }

    Future<ImportPreview> read(AppStore s, List<String> lines) async =>
        ImportParser.parseXlsBytes(
          store: s,
          bookId: s.books.first.id,
          bytes: utf8.encode(lines.join('\n')),
        );

    test('a shop guessed off a statement needs three rows', () async {
      final s = await store();
      final preview = await read(s, [
        'Date,Description,Debit,Credit,Balance',
        '2026-01-01,"QR PAYMENT-1, BAITHAK",100,,900',
        '2026-01-02,"QR PAYMENT-2, BAITHAK",100,,800',
        '2026-01-03,"QR PAYMENT-3, BAITHAK",100,,700',
        '2026-01-04,"QR PAYMENT-4, GYANU NEPAL",100,,600',
      ]);
      await s.commitImport(preview);
      // Three visits say it is a regular; one does not.
      expect(s.categories, contains('Baithak'));
      expect(s.categories, isNot(contains('Gyanu Nepal')));
      // The one-off still keeps its category on the entry itself.
      expect(s.transactions.map((e) => e.category), contains('Gyanu Nepal'));
    });

    test(
      "a category the file named joins, however few rows carry it",
      () async {
        final s = await store();
        final preview = await read(s, [
          'Date,Remark,Category,Cash In,Cash Out,Balance',
          '2026-01-01,Keratin,Beauty,,1500,900',
          '2026-01-02,Shrawan Wages,Wages,5000,,5900',
        ]);
        expect(preview.fileCategories, {'Beauty', 'Wages'});
        await s.commitImport(preview);
        expect(s.categories, containsAll(['Beauty', 'Wages']));
      },
    );

    test('an app that has imported nothing has only its own list', () async {
      final s = await store();
      expect(s.categories, AppStore.defaultCategories);
    });

    test('an entry keeps a category the list never held', () async {
      final s = await store();
      // Nothing registered it: the entry carries it on its own, and the
      // picker for that entry still offers it rather than dropping it.
      expect(
        s.categoriesFor(TransactionType.cashOut, keep: 'Beauty & Fashion'),
        contains('Beauty & Fashion'),
      );
    });
  });
}
