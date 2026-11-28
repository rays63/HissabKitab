import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/format.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../data/money_manager_reader.dart';
import '../../l10n/l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/account_type.dart';
import '../../widgets/option_sheet.dart';
import '../../widgets/pf.dart';

/// Brings a Money Manager backup in: pick the file, say which account
/// here each of theirs belongs to, see what will be added, then save.
class MoneyManagerScreen extends StatefulWidget {
  const MoneyManagerScreen({super.key});

  @override
  State<MoneyManagerScreen> createState() => _MoneyManagerScreenState();
}

/// Where one of their accounts goes: an account here, a new one, or left
/// out of the import.
const _newAccount = '\u0000new';
const _skipAccount = '\u0000skip';

class _MoneyManagerScreenState extends State<MoneyManagerScreen> {
  MoneyManagerBackup? backup;
  String fileName = '';

  /// Their account id → an account id here, [_newAccount] or
  /// [_skipAccount].
  final Map<String, String> choice = {};
  String? error;
  bool loading = false;
  bool saving = false;

  Future<void> _choose() async {
    setState(() => error = null);
    final result = await FilePicker.platform.pickFiles(withData: true);
    final file = result?.files.firstOrNull;
    final bytes = file?.bytes;
    if (file == null || bytes == null || !mounted) return;
    final l = context.l10n;
    setState(() => loading = true);
    // Let the spinner paint before the synchronous read.
    await Future<void>.delayed(const Duration(milliseconds: 16));
    try {
      final read = MoneyManagerReader.read(bytes);
      if (!mounted) return;
      setState(() {
        backup = read;
        fileName = file.name;
        choice
          ..clear()
          ..addEntries(
            read.accounts.map(
              (account) => MapEntry(account.id, _suggest(account)),
            ),
          );
      });
    } on MoneyManagerException catch (problem) {
      if (mounted) {
        setState(() => error = l.mmUnreadable(file.name, problem.reason));
      }
    } catch (problem) {
      if (mounted) {
        setState(() => error = l.importReadError(file.name, '$problem'));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// An account here with the same name is almost certainly the one.
  String _suggest(MoneyManagerAccount account) {
    final store = AppScope.read(context);
    final name = account.name.trim().toLowerCase();
    final match = store.books
        .where((book) => book.name.trim().toLowerCase() == name)
        .firstOrNull;
    return match?.id ?? _newAccount;
  }

  Future<void> _pickTarget(MoneyManagerAccount account) async {
    final store = AppScope.read(context);
    final l = context.l10n;
    final picked = await showOptionSheet<String>(
      context,
      title: account.name,
      selected: choice[account.id],
      options: () => [
        SheetOption(_newAccount, l.mmNewAccount, LucideIcons.plus),
        SheetOption(_skipAccount, l.mmSkipAccount, LucideIcons.x),
        for (final book in store.books)
          SheetOption(book.id, book.name, accountTypeIcon(book.accountType)),
      ],
    );
    if (picked != null) setState(() => choice[account.id] = picked);
  }

  /// The accounts that will take entries, creating any new ones first.
  Future<Map<String, String>> _mapping(AppStore store) async {
    final mapping = <String, String>{};
    for (final account in backup!.accounts) {
      final target = choice[account.id] ?? _skipAccount;
      if (target == _skipAccount) continue;
      mapping[account.id] = target == _newAccount
          ? await store.saveBook(
              name: account.name,
              type: _typeFor(account.group),
            )
          : target;
    }
    return mapping;
  }

  /// Their heading is a decent hint at the kind of account.
  static AccountType _typeFor(String group) {
    final name = group.toLowerCase();
    if (name.contains('bank')) return AccountType.bank;
    if (name.contains('card')) return AccountType.card;
    if (name.contains('cash')) return AccountType.cash;
    if (name.contains('loan') || name.contains('debt')) return AccountType.loan;
    if (name.contains('saving')) return AccountType.savings;
    if (name.contains('invest')) return AccountType.investment;
    return AccountType.other;
  }

  Future<void> _import() async {
    if (saving) return;
    setState(() => saving = true);
    final store = AppScope.read(context);
    final l = context.l10n;
    try {
      final added = await store.importMoneyManager(
        backup!,
        mapping: await _mapping(store),
      );
      if (!mounted) return;
      Navigator.pop(context);
      showPfToast(context, l.mmImported(added));
    } catch (problem) {
      if (mounted) {
        setState(() {
          saving = false;
          error = l.importReadError(fileName, '$problem');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.watch(context);
    final c = context.pf;
    final l = context.l10n;
    final read = backup;
    // What the current choices would add, without saving anything.
    final counts = read == null
        ? null
        : store.previewMoneyManager(
            read,
            mapping: {
              for (final account in read.accounts)
                if ((choice[account.id] ?? _skipAccount) != _skipAccount)
                  // A new account has nothing in it yet, so anything here
                  // counts as new; an existing one is checked properly.
                  account.id: choice[account.id] == _newAccount
                      ? _newAccount
                      : choice[account.id]!,
            },
          );
    final adding = counts == null
        ? 0
        : counts.byBook.values.fold<int>(
            0,
            (sum, preview) => sum + preview.importable.length,
          );
    final duplicates = counts == null
        ? 0
        : counts.byBook.values.fold<int>(
            0,
            (sum, preview) => sum + preview.duplicates.length,
          );
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: pagePadding,
          children: [
            PfHeader(
              title: l.mmTitle,
              subtitle: read == null ? null : fileName,
            ),
            const SizedBox(height: 14),
            if (read == null) ...[
              PfNote(icon: LucideIcons.info, text: l.mmBody),
              const SizedBox(height: 16),
              PfButton(
                label: loading ? l.mmReading : l.mmChooseFile,
                icon: LucideIcons.fileUp,
                spread: true,
                height: 56,
                onPressed: loading ? null : _choose,
              ),
            ] else ...[
              PfSectionLabel(l.mmAccountsFound(read.accounts.length)),
              const SizedBox(height: 8),
              PfCard(
                child: Column(
                  children: [
                    for (final (i, account) in read.accounts.indexed) ...[
                      if (i > 0) const PfDivider(),
                      PfPickerRow(
                        icon: LucideIcons.arrowRight,
                        label: account.group.isEmpty
                            ? account.name
                            : '${account.name} · ${account.group}',
                        value: switch (choice[account.id]) {
                          _newAccount || null => l.mmNewAccount,
                          _skipAccount => l.mmSkipAccount,
                          final id =>
                            store.bookById(id)?.name ?? l.mmNewAccount,
                        },
                        onTap: () => _pickTarget(account),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              PfCard(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.mmWillAdd(adding),
                      style: pfText(16, weight: w900, color: c.cashIn),
                    ),
                    if (duplicates > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        l.mmAlreadyHere(duplicates),
                        style: pfText(13, weight: w700, color: c.sub),
                      ),
                    ],
                    if (counts != null && counts.skipped > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        l.mmLeftOut(counts.skipped),
                        style: pfText(13, weight: w700, color: c.sub),
                      ),
                    ],
                    // Shown before saving so a misread file is obvious:
                    // an amount on the wrong side is easy to spot here
                    // and impossible to spot in a count.
                    if (adding > 0) ...[
                      const SizedBox(height: 12),
                      Text(
                        l.mmSample,
                        style: pfText(12.5, weight: w700, color: c.sub),
                      ),
                      const SizedBox(height: 6),
                      for (final row
                          in counts!.byBook.values
                              .expand((preview) => preview.importable)
                              .take(4))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${dateText('d MMM', row.occurredAt)} · '
                                  '${row.title}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: pfText(12.5, weight: w700),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                signedMoney(
                                  row.signedAmount,
                                  store.bookById(row.bookId)?.currency ?? 'NPR',
                                ),
                                style: pfText(
                                  12.5,
                                  weight: w900,
                                  color: c.amount(
                                    row.type == TransactionType.cashIn,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              PfButton(
                label: l.mmImport,
                icon: LucideIcons.check,
                spread: true,
                height: 56,
                onPressed: saving || adding == 0 ? null : _import,
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 14),
              PfErrorBanner(error!),
            ],
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}
