import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../utils/localized_name.dart';
import 'adaptive_shell.dart';
import 'admin_sidebar.dart';

/// Sidebar, title row and a body: the frame every accounting screen shares.
class AccountingPage extends StatelessWidget {
  final String route;
  final String title;
  final List<Widget> actions;
  final Widget child;
  const AccountingPage({
    super.key,
    required this.route,
    required this.title,
    required this.child,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminSidebar(currentRoute: route),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(context, children: [
                    Text(title,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    ...actions,
                  ]),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The white bordered box a table sits in.
class AccountingBox extends StatelessWidget {
  final Widget child;
  const AccountingBox({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 24),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: child,
    );
  }
}

/// An account's or category's name in the interface language.
String treasuryName(Map<String, dynamic> row) => nameInUi(row['name'], row['nameAr']);

String accountKindLabel(Object? kind, AppLocalizations l) => switch (kind) {
      'CASH' => l.kindCash,
      'BANK' => l.kindBank,
      _ => l.kindOther,
    };

String ledgerKindLabel(Object? kind, AppLocalizations l) => switch (kind) {
      'REVENUE' => l.ledgerKindRevenue,
      'EXPENSE' => l.ledgerKindExpense,
      'DEPOSIT' => l.ledgerKindDeposit,
      'WITHDRAWAL' => l.ledgerKindWithdrawal,
      'TRANSFER_IN' => l.ledgerKindTransferIn,
      'TRANSFER_OUT' => l.ledgerKindTransferOut,
      _ => '$kind',
    };

/// An amount typed with Arabic-Indic digits or separators, as a number; null if it isn't one.
double? parseAmount(String text) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final buffer = StringBuffer();
  for (final ch in text.trim().split('')) {
    final a = arabic.indexOf(ch);
    final p = persian.indexOf(ch);
    if (a >= 0) {
      buffer.write(a);
    } else if (p >= 0) {
      buffer.write(p);
    } else if (ch == '٫' || ch == ',' && !text.contains('.')) {
      buffer.write('.');
    } else if (ch != ',' && ch != '٬' && ch != ' ') {
      buffer.write(ch);
    }
  }
  return double.tryParse(buffer.toString());
}
