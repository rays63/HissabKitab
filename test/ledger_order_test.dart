import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/data/app_store.dart';
import 'package:paisa_flow/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An account is often opened after some of its entries happened — an
/// imported statement, or a payment recorded earlier in the day. The
/// opening balance still has to lead, or the running balance reads as
/// nonsense.
void main() {
  test('the opening balance leads however it is dated', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final id = await store.saveBook(name: 'Nabil', openingBalance: 125000);

    await store.saveTransaction(
      LedgerTransaction(
        id: 'rent',
        bookId: id,
        title: 'House rent',
        amount: 18000,
        type: TransactionType.cashOut,
        // Earlier the same day than the account itself.
        occurredAt: DateTime.now().subtract(const Duration(hours: 6)),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        category: 'Rent',
        paymentMode: 'Cash',
        notes: '',
        goalId: null,
        runningBalance: 0,
        externalReference: '',
        statementBalance: null,
        sequence: 0,
        importSource: '',
      ),
    );

    final rows = store.transactionsForBook(id);
    // Newest first in the ledger, so the opening balance is at the foot.
    expect(rows.last.isOpeningBalance, isTrue);
    // Read down the page: 1,25,000 then 1,07,000.
    final balances = rows.reversed.map((e) => e.runningBalance).toList();
    expect(balances, [125000, 107000]);
  });
}
