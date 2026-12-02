import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/tokens.dart';
import 'pf.dart';

/// Asks before a part-filled form is thrown away. Wrap the screen and say
/// when there is something worth keeping; leaving an untouched form still
/// closes straight away.
class DiscardGuard extends StatelessWidget {
  const DiscardGuard({super.key, required this.dirty, required this.child});

  /// Read when the user tries to leave, so it sees the latest input.
  final ValueGetter<bool> dirty;
  final Widget child;

  @override
  // Always intercepted, because typing in a field doesn't rebuild this
  // and a stale `canPop` would let the work go.
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final navigator = Navigator.of(context);
      if (!dirty() || await confirmDiscard(context)) navigator.pop();
    },
    child: child,
  );
}

/// "Leave without saving?" — true when the user wants to go anyway.
Future<bool> confirmDiscard(BuildContext context) async {
  final l = context.l10n;
  final c = context.pf;
  final leave = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l.discardTitle, style: pfText(19, weight: w900)),
      content: Text(
        l.discardBody,
        style: pfText(14, weight: w600, color: c.sub),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l.discardKeep, style: pfText(14, color: c.sub)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            l.discardLeave,
            style: pfText(14, weight: w900, color: c.cashOut),
          ),
        ),
      ],
    ),
  );
  return leave ?? false;
}
