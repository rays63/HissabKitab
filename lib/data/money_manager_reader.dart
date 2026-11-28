import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:sqlite3/sqlite3.dart';

import '../core/amount_input.dart' show maxAmount;

/// Reads a Money Manager (Realbyte) backup — a `.mmbak` file, which is a
/// SQLite database holding that app's accounts, categories and entries.
///
/// Column names differ between versions of that app, so every field is
/// looked up by a few spellings rather than assumed. A file whose tables
/// can't be recognised is refused outright: a half-understood backup
/// would be worse than none.
class MoneyManagerReader {
  const MoneyManagerReader._();

  static const source = 'Money Manager';

  /// Reads [bytes] into accounts and entries.
  ///
  /// Throws [MoneyManagerException] when the file isn't a backup this can
  /// read.
  static MoneyManagerBackup read(List<int> bytes) {
    final data = _database(bytes);
    // sqlite opens a path, so the bytes go to a scratch file that is
    // deleted as soon as the backup has been read.
    final file = File(
      '${Directory.systemTemp.path}/paisaflow_mm_'
      '${DateTime.now().microsecondsSinceEpoch}.db',
    )..writeAsBytesSync(data);
    Database? db;
    try {
      db = sqlite3.open(file.path, mode: OpenMode.readOnly);
      return _read(db);
    } on SqliteException catch (error) {
      throw MoneyManagerException(error.message);
    } finally {
      db?.close();
      try {
        file.deleteSync();
      } catch (_) {
        // A leftover in the system temp folder is harmless.
      }
    }
  }

  /// The database inside [bytes], unwrapped from its zip when there is one.
  static Uint8List _database(List<int> bytes) {
    var data = Uint8List.fromList(bytes);
    if (data.length > 4 && data[0] == 0x50 && data[1] == 0x4B) {
      final archive = ZipDecoder().decodeBytes(data);
      final file = archive.files
          .where((f) => f.isFile && _looksLikeDatabase(f.content as List<int>))
          .firstOrNull;
      if (file == null) {
        throw const MoneyManagerException('no database inside the zip');
      }
      data = Uint8List.fromList(file.content as List<int>);
    }
    if (!_looksLikeDatabase(data)) {
      throw const MoneyManagerException('not a database file');
    }
    return data;
  }

  static bool _looksLikeDatabase(List<int> bytes) {
    const header = 'SQLite format 3';
    if (bytes.length < header.length) return false;
    for (var i = 0; i < header.length; i++) {
      if (bytes[i] != header.codeUnitAt(i)) return false;
    }
    return true;
  }

  static MoneyManagerBackup _read(Database db) {
    final tables = [
      for (final row in db.select(
        "SELECT name FROM sqlite_master WHERE type='table'",
      ))
        row['name'] as String,
    ];
    final entryTable = _pick(tables, const [
      'inoutcome',
      'zinoutcome',
      'inout',
      'transactions',
    ]);
    if (entryTable == null) {
      throw const MoneyManagerException('no entries table');
    }
    final accounts = _accounts(db, tables);
    final categories = _categories(db, tables);

    final columns = _columns(db, entryTable);
    String? col(List<String> names) => _pick(columns, names);
    final date = col(const ['zdate', 'wdate', 'indate', 'date', 'ztime']);
    final amount = col(const ['zmoney', 'money', 'zamount', 'amount']);
    if (date == null || amount == null) {
      throw const MoneyManagerException('entries have no date or amount');
    }
    final kind = col(const ['do_type', 'dotype', 'ztype', 'type']);
    final title = col(const ['zcontent', 'content', 'memo', 'title', 'note']);
    final from = col(const ['assetuid', 'asset_uid', 'assetid', 'asset']);
    final to = col(const [
      'toassetuid',
      'to_asset_uid',
      'toassetid',
      'toasset',
    ]);
    final category = col(const [
      'categoryuid',
      'category_uid',
      'categoryid',
      'category',
    ]);

    final entries = <MoneyManagerEntry>[];
    for (final row in db.select('SELECT * FROM "$entryTable"')) {
      final when = _date(row[date]);
      final value = _amount(row[amount]);
      if (when == null || value == null) continue;
      final toId = to == null ? null : _id(row[to]);
      final named = category == null ? null : categories[_id(row[category])];
      final entry = MoneyManagerEntry(
        date: when,
        amount: value.abs(),
        kind: _kind(kind == null ? null : row[kind], toId, value),
        accountId: from == null ? '' : _id(row[from]),
        toAccountId: toId != null && toId.isNotEmpty ? toId : null,
        title: title == null ? '' : '${row[title] ?? ''}'.trim(),
        category: named?.name ?? '',
        subcategory: named?.sub ?? '',
      );
      if (entry.isValid) entries.add(entry);
    }
    if (accounts.isEmpty && entries.isEmpty) {
      throw const MoneyManagerException('nothing to import');
    }
    entries.sort((a, b) => a.date.compareTo(b.date));
    return MoneyManagerBackup(accounts: accounts, entries: entries);
  }

  static List<MoneyManagerAccount> _accounts(Database db, List<String> tables) {
    final table = _pick(tables, const [
      'assets',
      'zassets',
      'account',
      'zaccount',
      'accounts',
    ]);
    if (table == null) return const [];
    final columns = _columns(db, table);
    final id = _pick(columns, const ['uid', '_id', 'id', 'zuid']);
    final name = _pick(columns, const [
      'nic',
      'name',
      'zname',
      'assetname',
      'title',
    ]);
    if (id == null || name == null) return const [];
    final group = _pick(columns, const ['groupname', 'zgroup', 'grouptype']);
    return [
      for (final row in db.select('SELECT * FROM "$table"'))
        MoneyManagerAccount(
          id: _id(row[id]),
          name: '${row[name] ?? ''}'.trim(),
          group: group == null ? '' : '${row[group] ?? ''}'.trim(),
        ),
    ].where((a) => a.id.isNotEmpty && a.name.isNotEmpty).toList();
  }

  /// Category id → its name and, for a child category, its parent's.
  static Map<String, ({String name, String sub})> _categories(
    Database db,
    List<String> tables,
  ) {
    final table = _pick(tables, const ['zcategory', 'category', 'categories']);
    if (table == null) return const {};
    final columns = _columns(db, table);
    final id = _pick(columns, const ['uid', '_id', 'id']);
    final name = _pick(columns, const ['name', 'zname', 'nic', 'title']);
    if (id == null || name == null) return const {};
    final parent = _pick(columns, const ['puid', 'parentuid', 'pid', 'parent']);
    final rows = db.select('SELECT * FROM "$table"');
    final names = <String, String>{};
    final parents = <String, String>{};
    for (final row in rows) {
      final key = _id(row[id]);
      if (key.isEmpty) continue;
      names[key] = '${row[name] ?? ''}'.trim();
      final up = parent == null ? '' : _id(row[parent]);
      if (up.isNotEmpty && up != '0' && up != key) parents[key] = up;
    }
    return {
      for (final key in names.keys)
        key: parents.containsKey(key)
            // A child category becomes category + subcategory here.
            ? (name: names[parents[key]] ?? names[key]!, sub: names[key]!)
            : (name: names[key]!, sub: ''),
    };
  }

  static MoneyManagerKind _kind(Object? raw, String? toId, double amount) {
    if (toId != null && toId.isNotEmpty && toId != '0') {
      return MoneyManagerKind.transfer;
    }
    final value = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    return switch (value) {
      0 => MoneyManagerKind.income,
      1 => MoneyManagerKind.expense,
      null => amount < 0 ? MoneyManagerKind.expense : MoneyManagerKind.income,
      _ => MoneyManagerKind.transfer,
    };
  }

  static List<String> _columns(Database db, String table) => [
    for (final row in db.select('PRAGMA table_info("$table")'))
      row['name'] as String,
  ];

  /// The first of [wanted] that [names] has, ignoring case and `_`.
  static String? _pick(List<String> names, List<String> wanted) {
    String flat(String text) => text.toLowerCase().replaceAll('_', '');
    for (final want in wanted) {
      for (final name in names) {
        if (flat(name) == flat(want)) return name;
      }
    }
    return null;
  }

  static String _id(Object? raw) => raw == null ? '' : '$raw'.trim();

  static double? _amount(Object? raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse('${raw ?? ''}'.replaceAll(',', '').trim());
  }

  static DateTime? _date(Object? raw) {
    if (raw is num) {
      final value = raw.toInt();
      if (value > 100000000000) {
        return DateTime.fromMillisecondsSinceEpoch(value);
      }
      if (value > 100000000) {
        return DateTime.fromMillisecondsSinceEpoch(value * 1000);
      }
      return null;
    }
    final text = '${raw ?? ''}'.trim();
    if (text.isEmpty) return null;
    return DateTime.tryParse(text.replaceFirst(' ', 'T')) ??
        DateTime.tryParse(text.split(' ').first);
  }
}

/// What a backup held.
class MoneyManagerBackup {
  const MoneyManagerBackup({required this.accounts, required this.entries});

  final List<MoneyManagerAccount> accounts;
  final List<MoneyManagerEntry> entries;
}

/// One of the other app's accounts.
class MoneyManagerAccount {
  const MoneyManagerAccount({
    required this.id,
    required this.name,
    this.group = '',
  });

  final String id;
  final String name;

  /// The heading it sat under there (Cash, Bank, Card…), when it has one.
  final String group;
}

/// One row of the other app's ledger, before it becomes an entry here.
class MoneyManagerEntry {
  const MoneyManagerEntry({
    required this.date,
    required this.amount,
    required this.kind,
    required this.accountId,
    this.toAccountId,
    this.title = '',
    this.category = '',
    this.subcategory = '',
  });

  final DateTime date;

  /// Always positive; [kind] says which way it went.
  final double amount;
  final MoneyManagerKind kind;
  final String accountId;

  /// The other side of a transfer.
  final String? toAccountId;
  final String title;
  final String category;
  final String subcategory;

  bool get isValid => amount > 0 && amount <= maxAmount;
}

enum MoneyManagerKind { income, expense, transfer }

class MoneyManagerException implements Exception {
  const MoneyManagerException(this.reason);

  final String reason;

  @override
  String toString() => 'MoneyManagerException: $reason';
}
