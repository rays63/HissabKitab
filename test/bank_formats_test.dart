import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/data/category_rules.dart';
import 'package:paisa_flow/data/description_cleaner.dart';
import 'package:paisa_flow/data/import_parser.dart';
import 'package:paisa_flow/data/models.dart';
import 'package:paisa_flow/data/xlsx_writer.dart';

// Made-up lines in each bank's format; real statements stay local (see
// statement_import_test.dart).
void main() {
  group('Global IME descriptions', () {
    test('Fonepay QR keeps the merchant, drops the run-on remark', () {
      expect(
        cleanDescription(
          'FPS:FPQR:1300000001:5900:9800000000:NIBLNPKT:BHAT111142-AB12CD34EF5',
        ),
        'QR · Bhat',
      );
    });

    test('eSewa payments keep the remark', () {
      expect(
        cleanDescription(
          'MOS:eSewa:9800000001:books2MV280VF4DG:9800000000:600:LT',
        ),
        'eSewa · books',
      );
    });

    test('mobile banking transfers name the other person', () {
      const raw =
          'MOS:Trf to ASHA from RAM:Bills and Utilities2WDGLS66QR9:9800000000:650:FE';
      expect(
        cleanDescription(raw, type: TransactionType.cashOut),
        'Mobile banking · Asha · Bills and Utilities',
      );
      expect(
        cleanDescription(
          'MOS:Trf to RAM from SITA:Food and Drinks33XPVNCRFL5:9800000002:18:FEF',
          type: TransactionType.cashIn,
        ),
        'Mobile banking · Sita · Food and Drinks',
      );
    });

    test('connectIPS keeps the merchant', () {
      expect(
        cleanDescription(
          'CIPS/Others: 100200000000001/NPAY QR ACCOUNT/HIMAL TRADERS/MPBL16084/745946335/IPS',
        ),
        'IPS · Himal Traders',
      );
    });

    test('interest and the tax on it', () {
      expect(
        cleanDescription('34800000000001:Int.Pd:17-07-2026 to 17-10-2026'),
        'Interest',
      );
      expect(
        cleanDescription('34800000000001:WTax.Pd:17-07-2026to 17-10-2026'),
        'Tax on interest',
      );
    });
  });

  group('NMB', () {
    // Text as the PDF extracts it: the empty Debit or Credit cell is missing,
    // newest row first.
    const text = '''
Date
Value Date
Description
Debit
Credit
Balance
14-Apr-2026
13-Apr-2026
2020000000000001:Int.Pd:15-01-2026to 13-04-2026
12.05
1026.66
14-Apr-2026
13-Apr-2026
2020000000000001:WTax.Pd:15-01-
2026to 13-04-2026
0.72
1014.61
10-Apr-2026
10-Apr-2026
FBS:IBFT:1450000000:5376:NARBNPKA:
SITA KC
1000.00
1015.33
Transaction Summary
Opening Balance : 15.33
Closing Balance : 1026.66
''';

    test('direction comes from the balance chain', () {
      final (rows, ignored) = ImportParser.nmbRecords(text, 'b');
      expect(ignored, isEmpty);
      expect(
        [for (final r in rows) (r.type, r.amount)],
        [
          (TransactionType.cashIn, 1000.00),
          (TransactionType.cashOut, 0.72),
          (TransactionType.cashIn, 12.05),
        ],
      );
      expect(rows.first.occurredAt, DateTime(2026, 4, 10));
      expect(rows.first.statementBalance, 1015.33);
    });

    test('is recognised and its titles cleaned', () {
      expect(ImportParser.detectSource(text), isNull);
      expect(
        ImportParser.detectSource('$text\nNMB Bank\'s sustainability'),
        ImportParser.nmb,
      );
      expect(
        cleanDescription('FBS:IBFT:1450000000:5376:NARBNPKA:SITA KC'),
        'Fonepay · Sita KC',
      );
    });
  });

  group('Sanima and Siddhartha', () {
    test('Sanima is told apart from Nabil by the footer', () {
      const shared =
          "Electronic Account Statement\nAccount Holder's\nS.N\nWithdraw";
      expect(ImportParser.detectSource(shared), ImportParser.sanima);
      expect(
        ImportParser.detectSource(
          '$shared\nFor a certified statement, visit your nearest Nabil branch.',
        ),
        ImportParser.nabil,
      );
    });

    test('Sanima interbank credits name the sending bank', () {
      expect(cleanDescription('PCBLNPKA-77165887:'), 'IBFT · Prabhu Bank');
      expect(
        cleanDescription('RenewMBanking/015015'),
        'Mobile banking renewal',
      );
    });

    test("Siddhartha's sideways layout is recognised", () {
      expect(
        ImportParser.detectSource(
          'A C C O U N T  S T A T E M E N T\nT r a n s a c t i o n  D a t e\n'
          'W i t h d r a w\nA c c r u e d  I n t e r e s t\nS . N',
        ),
        ImportParser.siddhartha,
      );
    });

    test('Siddhartha transfer codes become readable titles', () {
      expect(
        cleanDescription(
          'Fund Trf to A/C PAYABLE IBFT (IN-light,CTZNNPKA;0 FUN',
        ),
        'IBFT · Citizens Bank · light',
      );
      // Truncated before the destination: the leftover is only a reference.
      expect(
        cleanDescription(
          'Fund Trf to A/C PAYABLE IBFT (IN-46433298SmZP,Mob FUN',
        ),
        'IBFT transfer',
      );
      expect(
        cleanDescription(
          'Fund Trf to NABIL BANK LTD (ESEW-9800000000,23887 FUN',
        ),
        'eSewa load',
      );
      expect(
        cleanDescription('cIPS Fund Trf Charge FEE ofFT/SBLIPS02cIPS/ANISH'),
        'connectIPS fee',
      );
      expect(
        cleanDescription(
          'cIPS Fund Trf frm IPS E-PAYMENT I-FUN IPS/SBLIPS02cIPS/RAYMOND',
        ),
        'IPS · Raymond',
      );
      expect(
        cleanDescription('SCBN /Raymond Maha/MOB_SIDBL_XP-'),
        'Mobile banking · Raymond Maha',
      );
    });

    test('a bank fee is categorised as such', () {
      expect(
        suggestCategory(
          'connectIPS fee',
          TransactionType.cashOut,
          rules: channelRules,
        ),
        'Bank fees',
      );
    });
  });

  group('Khalti', () {
    List<int> export(List<List<Object>> rows) => writeXlsx(
      sheetName: 'Statement',
      headers: const [
        'Transaction ID',
        'Transaction Type',
        'Transaction State',
        'Transaction Date',
        'Transaction Time',
        'Service',
        'Description',
        'From',
        'To',
        'Username',
        'Fullname',
        'Branch',
        'Purpose',
        'Remarks',
        'Reference',
        'Amount(-) Rs',
        'Amount(+) Rs',
        'Balance',
      ],
      rows: rows,
    );

    test('reads amounts, direction and the other party', () {
      final parsed = ImportParser.readXls(
        fileName: 'khalti.xls',
        bookId: 'b',
        bytes: export([
          [
            'tx2',
            'Event booking',
            'Completed',
            '2026-10-06',
            '10:16:07',
            '',
            'Payment of Rs 2550.0 to book an event.',
            'Ram (9800000000)',
            'Events Nepal (hello@example.com)',
            '',
            '',
            '',
            '',
            '',
            '',
            2550,
            '',
            10.1,
          ],
          [
            'tx1',
            'Bank deposit',
            'Completed',
            '2026-10-06',
            '10:13:48',
            '',
            'Fund added from Nabil Bank Limited.',
            'Nabil Bank Limited',
            'Ram (9800000000)',
            '',
            '',
            '',
            '',
            '',
            '',
            '',
            2560,
            2560.1,
          ],
          [
            'tx0',
            'Bank deposit',
            'Failed',
            '2026-10-05',
            '09:00:00',
            '',
            'Fund added.',
            'Nabil Bank Limited',
            'Ram (9800000000)',
            '',
            '',
            '',
            '',
            '',
            '',
            '',
            500,
            0.1,
          ],
        ]),
      );
      expect(parsed.source, ImportParser.khalti);
      expect(parsed.ignored, hasLength(1)); // the failed deposit
      final booking = parsed.rows.first;
      expect(booking.title, 'Event booking · Events Nepal');
      expect(booking.type, TransactionType.cashOut);
      expect(booking.amount, 2550);
      expect(booking.occurredAt, DateTime(2026, 10, 6, 10, 16, 7));
      expect(booking.externalReference, 'tx2');
      final deposit = parsed.rows.last;
      expect(deposit.title, 'Bank deposit · Nabil Bank Limited');
      expect(deposit.type, TransactionType.cashIn);
      expect(deposit.amount, 2560);
      expect(deposit.paymentMode, ImportParser.khalti);
    });
  });

  group('NIMB', () {
    test('transfer codes become readable titles', () {
      // "FT,<reference>,<the remark the user typed>,".
      expect(
        cleanDescription('FT,174787537,markhu,'),
        // A remark the user typed in lower case stays as they wrote it;
        // only the category made from it is capitalised.
        'Fund transfer · markhu',
      );
      expect(cleanDescription('22400208mFNQ,foood,'), 'QR · foood');
      expect(cleanDescription('142866873,EVBLNPKA;'), 'IBFT · Everest Bank');
      expect(cleanDescription('SNMANPKA-132791584:'), 'IBFT · Sanima Bank');
    });

    test('the remark is what the row is filed under', () {
      expect(
        merchantCategory(cleanDescription('FT,174787537,markhu,')),
        'Markhu',
      );
      // A reference with no remark names nothing.
      expect(merchantCategory(cleanDescription('142866873,EVBLNPKA;')), isNull);
    });

    test('its statement is told from the same template by the logo', () {
      // NIMB, Nabil and Sanima all print this JasperReports template and
      // the text names none of them, so detectSource can only guess; the
      // logo settles it. The real files are local (statement_import_test).
      const shared =
          'Electronic Account Statement\n'
          "Account Holder's Name :\nWithdraw\nS.N\nAccrued Interest";
      expect(ImportParser.detectSource(shared), ImportParser.sanima);
      expect(ImportParser.bankByLogo('no images here'.codeUnits), isNull);
    });

    test('every image in a PDF is hashed, the same way every time', () {
      List<int> pdf(String image) =>
          '%PDF-1.4\n<< /Subtype /Image /Width 400 >>\nstream\n'
                  '${image}endstream\n'
              .codeUnits;
      final once = ImportParser.imageHashes(pdf('a-logo'));
      expect(once, hasLength(1));
      expect(ImportParser.imageHashes(pdf('a-logo')), once);
      expect(ImportParser.imageHashes(pdf('another-logo')), isNot(once));
      expect(ImportParser.imageHashes('%PDF-1.4'.codeUnits), isEmpty);
    });
  });

  group('a ledger kept by hand', () {
    // Not a bank's statement: a spreadsheet of the user's own, with the
    // money in and out in named columns and their own categories.
    ParsedStatement read(List<String> lines) => ImportParser.readXls(
      fileName: 'ledger.csv',
      bookId: 'book',
      bytes: lines.join('\n').codeUnits,
    );

    test('cash in and cash out columns are read as credit and debit', () {
      final parsed = read([
        'Date,Remark,Category,Cash In,Cash Out,Balance,Counterparty',
        '2026-08-17,Shrawan Wages,Wages,32174.25,,32174.25,',
        '2026-08-19,Vegetables,Food,,370,31804.25,',
      ]);
      expect(parsed.rows, hasLength(2));
      final wages = parsed.rows.first;
      expect(wages.type, TransactionType.cashIn);
      expect(wages.amount, 32174.25);
      expect(wages.title, 'Shrawan Wages');
      final veg = parsed.rows.last;
      expect(veg.type, TransactionType.cashOut);
      expect(veg.amount, 370);
      expect(veg.statementBalance, 31804.25);
    });

    test("the sheet's own category wins over the keyword rules", () {
      final parsed = read([
        'Date,Remark,Category,Cash In,Cash Out,Balance',
        '2026-08-19,Chiya Dailo,Personal,,1495,100',
        '2026-08-20,Donut,,,940,99',
      ]);
      // Chiya would be Chiya by the rules; the ledger says Personal.
      expect(parsed.rows.first.category, 'Personal');
      // The column is the only say: a blank cell is uncategorised, not an
      // invitation to read the remark instead.
      expect(parsed.rows.last.category, 'Imported');
    });

    test('a date stored as an Excel serial number is a date', () {
      final parsed = read([
        'Date,Remark,Category,Cash In,Cash Out,Balance',
        '46251,Shrawan Wages,Wages,32174.25,,32174.25',
      ]);
      expect(parsed.rows.single.occurredAt, DateTime(2026, 8, 17));
    });

    test('totals and stray label rows are left out', () {
      final parsed = read([
        'Date,Remark,Category,Cash In,Cash Out,Balance',
        ',Formula,,,,',
        '2026-08-19,Vegetables,Food,,370,31804.25',
        ',Balance,,,,31804.25',
      ]);
      expect(parsed.rows, hasLength(1));
      expect(parsed.ignored, hasLength(2));
    });
  });
}
