import 'models.dart';

/// Suggests a category for an imported row from words in its description.
/// To add a rule, add a line to [categoryRules]; the first match wins.
///
/// [categoryRules] is what the money was for, [channelRules] is how it
/// moved. They are kept apart because the merchant or remark on the row
/// sits between them: "IPS · Raymond Maharjan · Karcha" is better filed
/// as Karcha than as a plain Transfer.
class CategoryRule {
  const CategoryRule(this.category, this.keywords, {this.type});

  final String category;

  /// Matched case-insensitively, ignoring punctuation. A keyword of five
  /// letters or more also matches inside a longer run of letters, because
  /// statements squash names together ("PANCHESHWORSTORE",
  /// "MANAKAMANABAKERY"); a shorter one has to stand as its own word, so
  /// "NEA" doesn't match "NEAR". "top up" also matches "topup".
  final List<String> keywords;

  /// Only rows of this type match; null for both.
  final TransactionType? type;
}

/// Below a keyword this short, a match inside a longer word is more often
/// an accident ("bar" in "barber") than a hit.
const _substringFrom = 5;

const categoryRules = [
  // ---- Money in -------------------------------------------------------
  // "MAGH SAL SNPC-BAJRA TECHNOLOGIES PRIVATE LIMITED" — a payroll credit.
  CategoryRule('Salary', [
    'salary',
    'snpc',
    'payroll',
  ], type: TransactionType.cashIn),
  CategoryRule('Remittance', ['remittance'], type: TransactionType.cashIn),
  // Bank interest and the tax withheld on it ("Int.Pd", "WTax.Pd").
  CategoryRule('Interest', ['Int Pd'], type: TransactionType.cashIn),
  CategoryRule('Dividend', ['dividend'], type: TransactionType.cashIn),
  CategoryRule('Tax', ['WTax'], type: TransactionType.cashOut),

  // ---- What the money was for ----------------------------------------
  // A share application through the bank: "Fund transfer for CASBA : SNOW".
  CategoryRule('Investment', [
    'asba',
    'casba',
    'ipo',
    'mero share',
    'share',
    'demat',
  ]),
  CategoryRule('Savings', ['saving', 'savings', 'sanchaya']),
  CategoryRule('Loan', ['loan', 'emi', 'instalment', 'installment']),
  CategoryRule('Rent', ['rent', 'kotha bhada', 'bhada']),
  CategoryRule('Utilities', [
    'NEA',
    'Khanepani',
    'utilities',
    'worldlink',
    'vianet',
    'subisu',
    'dishhome',
    'classictech',
    'internet',
    'wifi',
  ], type: TransactionType.cashOut),
  CategoryRule('Cellular topup', [
    'NTC',
    'Ncell',
    'topup',
    'prepaid',
    'recharge',
    'smart cell',
  ], type: TransactionType.cashOut),
  // A hospitality business is a place to eat, and the word would otherwise
  // be read as "hospital".
  // Chiya is its own line on a Nepali day, not a café outing: a chiya
  // remark on a transfer means the tea run, whoever the shop was.
  CategoryRule('Chiya', [
    'chiya',
    'chia',
    'tea shop',
  ], type: TransactionType.cashOut),
  CategoryRule('Cafe', [
    'cafe',
    'coffee',
    'cofee',
    'cappuccino',
    'tea house',
  ], type: TransactionType.cashOut),
  CategoryRule('Food', [
    'hospitality',
    'hotel',
    'momo',
    'mo mo',
    'restaurant',
    'resturant',
    'food',
    'khaja',
    'khana',
    'canteen',
    'bhojanalaya',
    'kitchen',
    'laphing',
    'chowmein',
    'panipuri',
    'chatpat',
    'sekuwa',
    'grill',
    'bakery',
    'pastry',
    'icecream',
    'ice cream',
    'dairy',
    'sweets',
    'thakali',
    'newa',
    'tiffin',
  ], type: TransactionType.cashOut),
  CategoryRule('Liquor', [
    'liquor',
    'liquors',
    'wine shop',
    'beer',
    'bhatti',
  ], type: TransactionType.cashOut),
  CategoryRule('Groceries', [
    'kirana',
    'pasal',
    'store',
    'stores',
    'mart',
    'megamart',
    'minimart',
    'bigmart',
    'salesberry',
    'bhatbhateni',
    'supermarket',
    'super market',
    'grocery',
    'groceries',
    'vegetable',
    'fruit',
    'fruits',
    'tarkari',
    'khudra',
    'meat',
    'masu',
    'poultry',
  ], type: TransactionType.cashOut),
  CategoryRule('Health', [
    'pharma',
    'pharmacy',
    'farmacy',
    'aausadhi',
    'ausadhi',
    'medical',
    'medicos',
    'hospital',
    'clinic',
    'dental',
    'diagnostic',
    'pathology',
    'optical',
  ], type: TransactionType.cashOut),
  CategoryRule('Personal care', [
    'barber',
    'salon',
    'parlour',
    'parlor',
    'beauty',
    'spa',
  ], type: TransactionType.cashOut),
  CategoryRule('Vehicle', [
    'helmet',
    'motorcycle',
    'moter cycle',
    'motor cycle',
    'workshop',
    'servicing',
    'spare parts',
    'auto parts',
    'puncture',
  ], type: TransactionType.cashOut),
  CategoryRule('Transport', [
    'petrol',
    'petroleum',
    'diesel',
    'fuel',
    'pump',
    'pathao',
    'indrive',
    'tootle',
    'taxi',
    'bus fare',
    'metro',
  ], type: TransactionType.cashOut),
  CategoryRule('Travel', [
    'trek',
    'trekking',
    'airlines',
    'air ticket',
    'tours',
    'travels',
    'resort',
    'lodge',
    'homestay',
  ], type: TransactionType.cashOut),
  CategoryRule('Entertainment', [
    'cinema',
    'movie',
    'qfx',
    'event',
    'ticket',
    'concert',
    'netflix',
    'spotify',
    'youtube',
  ], type: TransactionType.cashOut),
  CategoryRule('Education', [
    'school',
    'college',
    'tuition',
    'academy',
    'stationery',
    'book shop',
    'bookshop',
  ], type: TransactionType.cashOut),
  CategoryRule('Shopping', [
    'Daraz',
    'sastodeal',
    'shopping',
    'boutique',
    'fancy',
    'fency',
    'cosmetic',
    'jewel',
    'tailor',
    'trouser',
    'wear',
    'garment',
    'footwear',
    'outdoor',
    'electrical',
    'electricals',
    'electronics',
    'hardware',
    'furniture',
    'digital',
  ], type: TransactionType.cashOut),
];

/// How the money moved. Only reached when neither a rule above nor the
/// name on the row said anything about what it was for.
const channelRules = [
  CategoryRule('Bank fees', [
    'fee',
    'charge',
    'charges',
    'commission',
  ], type: TransactionType.cashOut),
  CategoryRule('Cash withdrawal', [
    'ATM',
    'CWDR',
    'withdrawal',
    'cash out',
    'cashout',
  ], type: TransactionType.cashOut),
  // Loading a wallet is the money leaving the bank, not a purchase.
  CategoryRule('Wallet top-up', [
    'loadesewa',
    'esewa load',
    'khalti load',
    'imepay load',
    'wallet load',
    'load wallet',
  ], type: TransactionType.cashOut),
  // Account to account, either way: fonepay, connectIPS, a bank's own app.
  CategoryRule('Transfer', [
    'fonepay',
    'connectips',
    'cips',
    'ibft',
    'ips',
    'mobank',
    'mobile banking',
    'fund transfer',
    'fund transferred',
    'money transferred',
    'bank deposit',
    'account transfer',
  ]),
];

/// Every category the rules can produce. An importer uses it to tell one
/// of ours from a name read off the row.
final ruleCategories = {
  for (final rule in [...categoryRules, ...channelRules]) rule.category,
};

/// The category of the first rule matching [text], or null.
String? suggestCategory(
  String text,
  TransactionType type, {
  List<CategoryRule> rules = categoryRules,
}) {
  final words = _flatten(text);
  // Two neighbouring words written together ("top up" → "topup").
  final squashed = words.replaceAll(' ', '');
  for (final rule in rules) {
    if (rule.type != null && rule.type != type) continue;
    for (final keyword in rule.keywords) {
      final want = _flatten(keyword);
      if (want.isEmpty) continue;
      final run = want.replaceAll(' ', '');
      // A phrase is matched as its words or run together; a single word
      // long enough to be unmistakable is matched inside longer runs too.
      if (words.contains(want) ||
          (run.length >= _substringFrom && squashed.contains(run))) {
        return rule.category;
      }
    }
  }
  return null;
}

/// Lowercase, punctuation to spaces, padded so a whole word can be found
/// with `contains(' word ')`.
String _flatten(String text) =>
    ' ${text.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ').trim()} ';
