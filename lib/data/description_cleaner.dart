import 'models.dart';

/// Turns a bank's raw transaction description into a short, readable title
/// that starts with how the money moved, e.g.
/// `QR PAYMENT-2308…ue2W, MEGA MART NAGAUN` → `QR · Mega Mart Nagaun`.
/// Unknown descriptions only get their spacing tidied. [type] picks the
/// other person in descriptions that name both sides of a transfer.
String cleanDescription(String raw, {TransactionType? type}) {
  final text = raw
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'[\s,|]+$'), '');
  // Global IME mobile banking: "MOS:Trf to A from B:<purpose><ref>:…".
  final transfer = _re(
    r'^MOS:Trf to (.+?) from (.+?):(.*?)[0-9A-Z]{11}:\d+:\d+:\w+$',
  ).firstMatch(text);
  if (transfer != null) {
    final other = type == TransactionType.cashIn ? transfer[2] : transfer[1];
    return _join('Mobile banking', [other, transfer[3]]);
  }
  for (final rule in _rules) {
    final match = rule.pattern.firstMatch(text);
    if (match != null) {
      final title = rule.title(match).trim();
      if (title.isNotEmpty) return title;
    }
  }
  return text;
}

/// Nepali bank SWIFT codes seen in transfer descriptions, so a row reads
/// "IBFT · Prabhu Bank" instead of "PCBLNPKA-77165887".
const _swiftNames = {
  'NARBNPKA': 'Nabil Bank',
  'NICENPKA': 'NIC Asia',
  'NIBLNPKT': 'Nepal Investment Mega',
  'SBLINPKA': 'Siddhartha Bank',
  'SNMANPKA': 'Sanima Bank',
  'PCBLNPKA': 'Prabhu Bank',
  'KMBLNPKA': 'Kumari Bank',
  'CTZNNPKA': 'Citizens Bank',
  'LXBLNPKA': 'Laxmi Sunrise',
  'MBLNNPKA': 'Machhapuchchhre Bank',
  'GLBBNPKA': 'Global IME Bank',
  'NMBBNPKA': 'NMB Bank',
  'HIMANPKA': 'Himalayan Bank',
  'EVBLNPKA': 'Everest Bank',
  'ADBLNPKA': 'Agricultural Development Bank',
  'RBBANPKA': 'Rastriya Banijya Bank',
  'SCBLNPKA': 'Standard Chartered',
  'PRVUNPKA': 'Prabhu Bank',
};

/// The bank behind a SWIFT code, or the code itself when unknown.
String bankFromSwift(String code) =>
    _swiftNames[code.toUpperCase()] ?? code.toUpperCase();

/// Fallback titles the cleaner produces when a description carries no
/// merchant or person. Too generic to learn a category from.
const genericImportTitles = {
  'imported transaction',
  'qr payment',
  'esewa payment',
  'esewa load',
  'esewa withdrawal',
  'khalti load',
  'ips transfer',
  'fonepay transfer',
  'mobile banking',
  'atm withdrawal',
  'remittance',
  'interest',
  'tax on interest',
  'ibft charges',
};

/// Channels whose last part is a shop or a remark the user typed, so it
/// says what the money was for: "QR · Baithak", "Mobile banking · Khana".
const _namedChannels = {
  'QR',
  'eSewa',
  'Khalti',
  'Mobile banking',
  'Fund transfer',
};

/// Channels where the part after the channel is the other side of a
/// transfer, not a purpose, so only a third part is worth reading:
/// "IPS · Raymond Maharjan · Karcha".
const _transferChannels = {'IPS', 'IBFT', 'Fonepay'};

/// Banks and wallets by their short name: the other side of a transfer,
/// never what the money was for.
const _institutions = {
  'nabil',
  'nic',
  'nic asia',
  'nicasia',
  'siddhartha',
  'sanima',
  'prabhu',
  'kumari',
  'citizens',
  'laxmi',
  'sunrise',
  'everest',
  'himalayan',
  'machhapuchchhre',
  'global',
  'global ime',
  'ime',
  'nmb',
  'rbb',
  'adbl',
  'standard chartered',
  'esewa',
  'khalti',
  'imepay',
  'fonepay',
  'connectips',
};

/// Remarks that name nothing — a label the bank's own form left behind.
const _fillerRemarks = {
  'remark',
  'remarks',
  'payment',
  'paid',
  'pay',
  'transfer',
  'trf',
  'fund',
  'cash',
  'none',
  'test',
  'nil',
  'null',
};

/// The shop or remark a cleaned [title] names, as a category: "QR ·
/// Baithak" → `Baithak`, "IPS · Raymond Maharjan · chiya" → `Chiya`.
///
/// Null when the row names nobody ("QR payment"), names only a bank, or
/// leaves behind a reference rather than a word. Used after the keyword
/// rules and before the ones about how the money moved, so a row that
/// would otherwise be a nameless "Imported" or "Transfer" is filed under
/// the place it was spent.
String? merchantCategory(String title) {
  final text = title.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty || genericImportTitles.contains(text.toLowerCase())) {
    return null;
  }
  final parts = text.split(' · ').map((part) => part.trim()).toList();
  final String name;
  if (parts.length == 1) {
    // eSewa's own statement writes "Paid for MERCHANT".
    final paid = _re(r'^Paid for (.+)$').firstMatch(text);
    if (paid == null) return null;
    name = paid[1]!.trim();
  } else {
    final channel = parts.first;
    if (_transferChannels.contains(channel) && parts.length < 3) return null;
    if (!_namedChannels.contains(channel) &&
        !_transferChannels.contains(channel)) {
      return null;
    }
    name = parts.last;
  }
  return _asCategory(name);
}

/// A name turned into a category, or null when it isn't one: too short,
/// a bank, a reference number or a word that means nothing on its own.
String? _asCategory(String name) {
  // "Vaidya Energy PVT. L" and "Vaidya Energy PVT" are one shop cut at
  // two lengths, so the company form goes and they meet again.
  // Cut again until nothing comes off: "PVT. L" is two pieces of one.
  var cleaned = _tidy(name);
  for (var i = 0; i < 4; i++) {
    final shorter = cleaned
        .replaceAll(RegExp(r'[.,;:]+$'), '')
        .replaceAll(
          _re(r'\s+(p(vt)?\.?\s*(ltd?\.?)?|ltd?\.?|inc\.?|co\.?|l)$'),
          '',
        )
        .trim();
    if (shorter == cleaned) break;
    cleaned = shorter;
  }
  if (cleaned.length < 4) return null;
  final lower = cleaned.toLowerCase();
  if (_fillerRemarks.contains(lower) || _institutions.contains(lower)) {
    return null;
  }
  // A reference, not a name: "9843692200", "19580139a3a8".
  if (RegExp(r'\d{4}').hasMatch(cleaned)) return null;
  if (!RegExp('[A-Za-z]{3}').hasMatch(cleaned)) return null;
  // The other bank in a transfer says nothing about what it was for.
  if (lower.contains('bank') ||
      _swiftNames.values.any((bank) => bank.toLowerCase() == lower)) {
    return null;
  }
  final short = cleaned.length <= 24
      ? cleaned
      : cleaned.substring(0, 24).replaceAll(RegExp(r'\s+\S*$'), '');
  return short[0].toUpperCase() + short.substring(1);
}

/// How the money moved, read from the bank's code at the start of the
/// description: 'QR', 'connectIPS', 'Fonepay transfer', 'Mobile banking',
/// 'ATM', 'eSewa' or 'Khalti'. Null when no code is recognised; the
/// importer then falls back to the bank's name.
String? channelOf(String raw) {
  final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  bool has(String pattern) =>
      RegExp(pattern, caseSensitive: false).hasMatch(text);
  // QR before Mobile banking: Nabil writes QR as "MPAYFPQR".
  if (has(r'^(QR PAYMENT|MPAY ?FPQR|NQR-|FPS:FPQR)')) return 'QR';
  // eSewa before Mobile banking: Global IME writes eSewa as "MOS:eSewa".
  if (has(r'^(Load ?eSewa|eSewa Load|ESWWD:|MOS:eSewa)')) return 'eSewa';
  if (has(r'^(Khalti Load|Load Wallet Khalti)')) return 'Khalti';
  // Plain IPS/<bank>/ credits are bulk interbank payments (dividends,
  // salaries); close enough to connectIPS that they share one mode.
  if (has(r'^(c?IPS/|CIPS)') || has(r'ACCOUNTFT:')) return 'connectIPS';
  if (has(r'^(FPY|FON|FBS):IBFT') || has(r'\|\s*IBFT')) {
    return 'Fonepay transfer';
  }
  if (has(r'^(MoBank|MPAY[ A-Z0-9]|MOS:Trf)')) return 'Mobile banking';
  if (has(r'^(ATM WDL|CWDR/)')) return 'ATM';
  return null;
}

class _Rule {
  const _Rule(this.pattern, this.title);

  final RegExp pattern;
  final String Function(RegExpMatch match) title;
}

RegExp _re(String pattern) => RegExp(pattern, caseSensitive: false);

/// "Channel · part · part", leaving out empty parts.
String _join(String channel, List<String?> parts) {
  final kept = [
    for (final part in parts)
      if (part != null && _tidy(part).isNotEmpty) _tidy(part),
  ];
  return kept.isEmpty ? '' : [channel, ...kept].join(' · ');
}

/// Collapses spacing and drops stray separators and trailing terminal
/// numbers ("ALKA CANTEEN 2" → "Alka Canteen").
String _tidy(String value) => _nice(
  value
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s,/:|-]+|[\s,/:|-]+$'), '')
      .replaceAll(RegExp(r'\s+\d{1,3}$'), ''),
);

/// Capitalises SHOUTED words longer than three letters; short ones
/// (NTC, PVT., L.N.) are usually abbreviations and stay as they are.
String _nice(String value) => value
    .split(' ')
    .map((word) {
      final letters = word.replaceAll(RegExp(r'[^A-Za-z]'), '');
      if (letters.length <= 3 || letters != letters.toUpperCase()) {
        return word;
      }
      return word[0] + word.substring(1).toLowerCase();
    })
    .join(' ');

final _rules = <_Rule>[
  // Siddhartha interbank transfers: the remark the user typed, then the
  // destination bank's SWIFT: "Fund Trf to A/C PAYABLE IBFT (IN-cash,
  // NARBNPKA;12 FUN".
  _Rule(
    _re(r'^Fund Trf to A/C PAYABLE IBFT \(IN-([^,]*),\s*([A-Z]{8})'),
    (m) => _join('IBFT', [bankFromSwift(m[2]!), m[1]]),
  ),
  // The same transfer where the bank truncated the line before the
  // destination: the leftover is a reference, not a name.
  _Rule(_re(r'^Fund Trf to A/C PAYABLE IBFT'), (_) => 'IBFT transfer'),
  // Same, to a named bank: "Fund Trf to NABIL BANK LTD (ESEW-98…" is a
  // wallet top-up through that bank.
  _Rule(_re(r'^Fund Trf to (.+?)\s*\(ESEW-'), (_) => 'eSewa load'),
  _Rule(_re(r'^Fund Trf to ([^(]+?)\s*\('), (m) => _join('IBFT', [m[1]])),
  // Siddhartha connectIPS: a charge, or money in.
  _Rule(_re(r'^c?IPS Fund Trf Charge'), (_) => 'connectIPS fee'),
  _Rule(
    _re(r'^c?IPS Fund Trf frm.*?cIPS/(\w+)$'),
    (m) => _join('IPS', [m[1]]).ifEmpty('IPS transfer'),
  ),
  _Rule(_re(r'^c?IPS Fund Trf'), (_) => 'IPS transfer'),
  // Siddhartha mobile banking: "SCBN /Raymond Maha/MOB_SIDBL_XP-".
  _Rule(
    _re(r'^SCBN\s*/([^/]*)/'),
    (m) => _join('Mobile banking', [m[1]]).ifEmpty('Mobile banking'),
  ),
  // Sanima interbank credit: "PCBLNPKA-77165887:".
  _Rule(
    _re(r'^([A-Z]{8})-\d+:?$'),
    (m) => _join('IBFT', [bankFromSwift(m[1]!)]),
  ),
  // NIMB interbank transfer: a reference then the bank it went to,
  // "142866873,EVBLNPKA;".
  _Rule(
    _re(r'^(\d{6,}),\s*([A-Z]{8,11});?,?$'),
    (m) => _join('IBFT', [bankFromSwift(m[2]!)]),
  ),
  // NIMB fund transfer and Fonepay QR, both ending in the remark the
  // user typed: "FT,174787537,markhu,", "22400208mFNQ,foood,".
  _Rule(
    _re(r'^FT,\s*\d+\s*,(.*)$'),
    (m) => _join('Fund transfer', [m[1]]).ifEmpty('Fund transfer'),
  ),
  _Rule(
    _re(r'^\d{8}[A-Za-z0-9]{4},(.*)$'),
    (m) => _join('QR', [m[1]]).ifEmpty('QR payment'),
  ),
  // NIC Asia interbank transfer, written as the other bank's SWIFT code
  // and the account it went to: "GRDBLNPKA;1220010125159…/291520554".
  _Rule(
    _re(r'^([A-Z]{8,11});\s*\d+\s*/\s*\d+$'),
    (m) => _join('IBFT', [bankFromSwift(m[1]!)]),
  ),
  _Rule(_re(r'^RenewMBanking'), (_) => 'Mobile banking renewal'),
  // Global IME Fonepay QR: "FPS:FPQR:<id>:<n>:<phone>:<bank>:MERCHANT" with
  // the remark ("111142-<ref>") run on.
  _Rule(
    _re(r'^FPS:FPQR:(?:[^:]*:){4}(.*?)(?:\d{6}-\S*)?$'),
    (m) => _join('QR', [m[1]]).ifEmpty('QR payment'),
  ),
  // Global IME eSewa payments: "MOS:eSewa:<id>:<remark><ref>:<phone>:…".
  _Rule(
    _re(r'^MOS:eSewa:\d+:(.*?)[0-9A-Z]{11}:\d+:\d+:\w+$'),
    (m) => _join('eSewa', [m[1]]).ifEmpty('eSewa payment'),
  ),
  _Rule(_re(r'^MOS:eSewa'), (_) => 'eSewa payment'),
  // Global IME connectIPS: "CIPS/Others: <acct>/<via>/MERCHANT/<bank>…".
  _Rule(
    _re(r'^CIPS/[^:]*:\s*\d+/[^/]*/([^/]*)'),
    (m) => _join('IPS', [m[1]]).ifEmpty('IPS transfer'),
  ),
  // Interest and the tax on it: "<account>:Int.Pd:…", "<account>:WTax.Pd:…".
  _Rule(_re(r'^\d+:Int\.Pd:'), (_) => 'Interest'),
  _Rule(_re(r'^\d+:WTax\.Pd:'), (_) => 'Tax on interest'),
  // NMB Fonepay interbank: "FBS:IBFT:<id>:<n>:<bank>:NAME".
  _Rule(
    _re(r'^FBS:IBFT:(?:[^:]*:)*([^:]*)$'),
    (m) => _join('Fonepay', [m[1]]).ifEmpty('Fonepay transfer'),
  ),
  // NIC Asia QR: "QR PAYMENT-<id>, MERCHANT".
  _Rule(_re(r'^QR PAYMENT-\S*?,\s*(.*)$'), (m) => _join('QR', [m[1]])),
  _Rule(_re(r'^QR PAYMENT'), (_) => 'QR payment'),
  // Nabil Fonepay QR: "MPAYFPQR,<id>,MERCHANT,remark".
  _Rule(
    _re(r'^MPAY ?FPQR,?([^,]*),?([^,]*),?(.*)$'),
    (m) => _join('QR', [m[2], m[3]]).ifEmpty('QR payment'),
  ),
  _Rule(
    _re(r'^NQR-[^,]*,?(.*)$'),
    (m) => _join('QR', [m[1]]).ifEmpty('QR payment'),
  ),
  // Wallet loads and withdrawals.
  _Rule(_re(r'^(Load ?eSewa|eSewa Load)'), (_) => 'eSewa load'),
  _Rule(_re(r'^(Khalti Load|Load Wallet Khalti)'), (_) => 'Khalti load'),
  _Rule(_re(r'^ESWWD:'), (_) => 'eSewa withdrawal'),
  // connectIPS account transfers: "CIPS//ACCOUNTFT:Name/remark".
  _Rule(
    _re(r'^(?:c?IPS/+(?:CIPS-?)?)?ACCOUNTFT:([^/]*)/?(.*)$'),
    (m) => _join('IPS', [m[1], m[2]]).ifEmpty('IPS transfer'),
  ),
  _Rule(
    _re(r'^c?IPS/+CIPS-?(.*)$'),
    (m) => _join('IPS', [m[1]]).ifEmpty('IPS transfer'),
  ),
  // IPS credits: "IPS/NMB/12.5%CBBLDIV8182043547" is a CBBL dividend.
  _Rule(
    _re(r'^IPS/[A-Z]*/.*?(\d+(?:\.\d+)?%)\s*([A-Z]+?)\s*DIV'),
    (m) => 'IPS · ${m[1]} ${m[2]!.toUpperCase()} dividend',
  ),
  _Rule(_re(r'^IPS/([A-Z]*)/(.*)$'), (m) => _join('IPS', [m[1], m[2]])),
  // Fonepay interbank transfers: "FPY:IBFT:<id>:<n>:<bank>:<bank>:NAME".
  _Rule(
    _re(r'^(?:FPY|FON):IBFT:(?:[^:]*:){4}([^:]*)$'),
    (m) => _join('Fonepay', [m[1]]).ifEmpty('Fonepay transfer'),
  ),
  _Rule(_re(r'^(?:FPY|FON):IBFT'), (_) => 'Fonepay transfer'),
  // Mobile banking: "MoBank, remark ,TraceID-<id>", "MPAY NABIL,".
  _Rule(
    _re(r'^MoBank,\s*(.*?)\s*,?\s*TraceID'),
    (m) => _join('Mobile banking', [m[1]]).ifEmpty('Mobile banking'),
  ),
  _Rule(_re(r'^MPAY ?([A-Z0-9]+)'), (m) => _join('Mobile banking', [m[1]])),
  // Topups.
  _Rule(_re(r'^NT Prepaid Topup'), (_) => 'Topup · NT prepaid'),
  _Rule(_re(r'^Ncell Topup'), (_) => 'Topup · Ncell'),
  // Cash withdrawals.
  _Rule(_re(r'^(ATM WDL|CWDR/)'), (_) => 'ATM withdrawal'),
  // Remittances: "NPS/URP…#REMI…", "CEMT / <ref> / JPN".
  _Rule(_re(r'^NPS/.*REMI'), (_) => 'Remittance'),
  _Rule(
    _re(r'^CEMT\s*/\s*\d+\s*/\s*([A-Z]{3})$'),
    (m) => 'Remittance (${m[1]!.toUpperCase()})',
  ),
  // Share applications: "Fund transfer for CASBA : ECOLP" (a stock symbol,
  // so it stays in capitals).
  _Rule(
    _re(r'^Fund transfer for C?ASBA\s*:\s*(\S.*)$'),
    (m) => 'ASBA · ${m[1]!.trim().toUpperCase()}',
  ),
  // Standard Chartered: "<id> NAME| IBFTCHARGES|", "<id> NAME|<id>|IBFT|<n>".
  _Rule(_re(r'^\d+ [^|]*\|\s*IBFT ?CHARGES'), (_) => 'IBFT charges'),
  _Rule(_re(r'^\d+ ([^|]*)\|[^|]*\|\s*IBFT\b'), (m) => _join('IBFT', [m[1]])),
];

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
