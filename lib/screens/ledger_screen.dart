import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../widgets/accounting_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/error_dialog.dart';
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Money in and out of the treasury accounts: add an entry, transfer, void.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key});

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  static const _pageSize = 20;
  static const _kinds = ['REVENUE', 'EXPENSE', 'DEPOSIT', 'WITHDRAWAL', 'TRANSFER_IN', 'TRANSFER_OUT'];
  static final _day = DateFormat('yyyy-MM-dd');
  static final _stamp = DateFormat('yyyy-MM-dd HH:mm');

  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> _categories = [];
  List<Store> _stores = [];
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _totals;
  int _totalCount = 0;
  int _page = 0;
  bool _loading = true;
  String? _error;

  int? _accountId;
  String? _kind;
  int? _categoryId;
  String? _status;
  DateTimeRange? _range;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadLists();
      _load();
    });
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _loadLists() async {
    final token = context.read<AuthState>().token;
    if (token == null) return _redirectLogin();
    try {
      final api = ApiClient();
      final results = await Future.wait([
        api.getTreasuryAccounts(token),
        api.getAccountingCategories(token),
        api.getStoresForPicker(token).catchError((_) => <Store>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _accounts = results[0] as List<Map<String, dynamic>>;
        _categories = results[1] as List<Map<String, dynamic>>;
        _stores = results[2] as List<Store>;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) _redirectLogin();
    } catch (_) {}
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) return _redirectLogin();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiClient().getLedger(token, {
        if (_accountId != null) 'accountId': '$_accountId',
        if (_kind != null) 'kind': _kind!,
        if (_categoryId != null) 'categoryId': '$_categoryId',
        if (_status != null) 'status': _status!,
        if (_range != null) 'from': _day.format(_range!.start),
        if (_range != null) 'to': _day.format(_range!.end),
        'page': '$_page',
        'size': '$_pageSize',
      });
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _totals = data['totals'] as Map<String, dynamic>?;
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? _items.length;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _redirectLogin();
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _refilter(VoidCallback change) {
    setState(() {
      change();
      _page = 0;
    });
    _load();
  }

  Future<void> _afterChange(Future<void> Function(String token) action) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      await action(token);
      if (!mounted) return;
      await _loadLists(); // balances moved
      _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  Future<void> _addEntry() async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _EntryDialog(
        accounts: _accounts.where((a) => a['active'] == true).toList(),
        categories: _categories.where((c) => c['active'] == true).toList(),
        stores: _stores,
      ),
    );
    if (body == null || !mounted) return;
    await _afterChange((token) => ApiClient().createLedgerEntry(token, body));
  }

  Future<void> _transfer() async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _TransferDialog(accounts: _accounts.where((a) => a['active'] == true).toList()),
    );
    if (body == null || !mounted) return;
    await _afterChange((token) => ApiClient().transferBetweenAccounts(token, body));
  }

  Future<void> _void(Map<String, dynamic> e) async {
    final l = context.l;
    final reason = TextEditingController();
    final isTransfer = e['transferGroup'] != null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.voidEntryQ),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${ledgerKindLabel(e['kind'], l)} · ${riyalText(e['amount'])}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(isTransfer ? l.voidTransferNote : l.voidEntryNote,
                style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.outline)),
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              maxLength: 300,
              decoration: InputDecoration(labelText: l.voidReason, counterText: ''),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.voidEntry)),
        ],
      ),
    );
    final why = reason.text.trim();
    reason.dispose();
    if (ok != true || !mounted) return;
    await _afterChange((token) => ApiClient().voidLedgerEntry(token, (e['id'] as num).toInt(), why));
  }

  Future<void> _pickRange() async {
    final r = await showWizardDateRangePicker(context, initial: _range);
    if (r != null) _refilter(() => _range = r);
  }

  String _accountName(Map<String, dynamic> a) => treasuryName(a);

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final canManage = context.watch<AuthState>().hasPermission('MANAGE_ACCOUNTING');
    final categories = _categories
        .where((c) => _kind == null || c['kind'] == _kind)
        .toList();
    return AccountingPage(
      route: Routes.ledger,
      title: l.navLedger,
      actions: [
        if (canManage) ...[
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: Text(l.addLedgerEntry),
            onPressed: _accounts.any((a) => a['active'] == true) ? _addEntry : null,
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.swap_horiz, size: 18),
            label: Text(l.transferMoney),
            onPressed: _accounts.where((a) => a['active'] == true).length >= 2 ? _transfer : null,
          ),
        ],
        IconButton(
            icon: const Icon(Icons.refresh_outlined),
            tooltip: l.refresh,
            onPressed: () async {
              await _loadLists();
              _load();
            }),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              WizardFilterDropdown<int?>(
                value: _accountId,
                hint: l.allAccounts,
                items: [
                  DropdownMenuItem(value: null, child: Text(l.allAccounts)),
                  for (final a in _accounts)
                    DropdownMenuItem(value: (a['id'] as num).toInt(), child: Text(_accountName(a))),
                ],
                onChanged: (v) => _refilter(() => _accountId = v),
              ),
              WizardFilterDropdown<String?>(
                value: _kind,
                hint: l.allTypes,
                items: [
                  DropdownMenuItem(value: null, child: Text(l.allTypes)),
                  for (final k in _kinds) DropdownMenuItem(value: k, child: Text(ledgerKindLabel(k, l))),
                ],
                onChanged: (v) => _refilter(() {
                  _kind = v;
                  // A category belongs to one kind; drop it when the kind changes.
                  final c = _categories.where((c) => (c['id'] as num).toInt() == _categoryId).firstOrNull;
                  if (c != null && v != null && c['kind'] != v) _categoryId = null;
                }),
              ),
              WizardFilterDropdown<int?>(
                value: categories.any((c) => (c['id'] as num).toInt() == _categoryId) ? _categoryId : null,
                hint: l.allCategories,
                items: [
                  DropdownMenuItem(value: null, child: Text(l.allCategories)),
                  for (final c in categories)
                    DropdownMenuItem(value: (c['id'] as num).toInt(), child: Text(treasuryName(c))),
                ],
                onChanged: (v) => _refilter(() => _categoryId = v),
              ),
              WizardFilterDropdown<String?>(
                value: _status,
                hint: l.selectStatus,
                items: [
                  DropdownMenuItem(value: null, child: Text(l.selectStatus)),
                  DropdownMenuItem(value: 'ACTIVE', child: Text(l.active)),
                  DropdownMenuItem(value: 'VOIDED', child: Text(l.entryVoided)),
                ],
                onChanged: (v) => _refilter(() => _status = v),
              ),
              WizardFilterDateRange(
                range: _range,
                onTap: _pickRange,
                onClear: () => _refilter(() => _range = null),
              ),
            ]),
          ),
          if (_totals != null)
            Padding(
              padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
              child: Wrap(spacing: 24, runSpacing: 4, children: [
                Text('${l.ledgerTotalRevenue}: ${riyalText(_totals!['revenue'])}'),
                Text('${l.ledgerTotalExpenses}: ${riyalText(_totals!['expenses'])}'),
                Text('${l.ledgerTotalDeposits}: ${riyalText(_totals!['deposits'])}'),
                Text('${l.ledgerTotalWithdrawals}: ${riyalText(_totals!['withdrawals'])}'),
              ]),
            ),
          Expanded(child: _table(scheme, canManage)),
        ],
      ),
    );
  }

  static const _incoming = {'REVENUE', 'DEPOSIT', 'TRANSFER_IN'};

  Widget _table(ColorScheme scheme, bool canManage) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((e) {
      final voided = e['status'] == 'VOIDED';
      final amount = (e['amount'] as num?) ?? 0;
      final signed = _incoming.contains(e['kind']) ? amount : -amount;
      final dim = voided ? TextStyle(color: scheme.outline, decoration: TextDecoration.lineThrough) : null;
      final detail = [
        if ('${e['note'] ?? ''}'.isNotEmpty) '${e['note']}',
        if ('${e['reference'] ?? ''}'.isNotEmpty) '${e['reference']}',
      ].join(' · ');
      String when() {
        try {
          return _stamp.format(DateTime.parse('${e['occurredAt']}').toLocal());
        } catch (_) {
          return '—';
        }
      }

      return DataRow(cells: [
        DataCell(Text(when(), style: dim)),
        DataCell(Text(isolate('${e['accountName'] ?? '—'}'), style: dim)),
        DataCell(Text(ledgerKindLabel(e['kind'], l), style: dim)),
        DataCell(Text(
            e['categoryName'] == null
                ? '—'
                : isolate(nameInUi(e['categoryName'], e['categoryNameAr'])),
            style: dim)),
        DataCell(Text(riyalSignedText(signed),
            style: voided
                ? dim
                : TextStyle(fontWeight: FontWeight.w700, color: signed < 0 ? scheme.error : const Color(0xFF2E7D32)))),
        DataCell(ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Text(detail.isEmpty ? '—' : isolate(detail),
                maxLines: 2, overflow: TextOverflow.ellipsis, style: dim))),
        DataCell(Tooltip(
          message: voided ? '${e['voidReason'] ?? ''}' : '',
          child: Text(voided ? l.entryVoided : l.active,
              style: TextStyle(fontWeight: FontWeight.w600, color: voided ? scheme.outline : const Color(0xFF2E7D32))),
        )),
        DataCell(canManage && !voided
            ? IconButton(
                icon: const Icon(Icons.block_outlined, size: 18),
                tooltip: l.voidEntry,
                onPressed: () => _void(e),
              )
            : const SizedBox.shrink()),
      ]);
    }).toList();

    return AccountingBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: _error != null
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, style: TextStyle(color: scheme.error)),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _load, child: Text(l.retry)),
                    ]),
                  )
                : (!_loading && rows.isEmpty)
                    ? Center(child: Text(l.noLedgerEntries))
                    : LayoutBuilder(
                        builder: (_, c) => SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: c.maxWidth),
                            child: SingleChildScrollView(
                              child: DataTable(
                                showCheckboxColumn: false,
                                columnSpacing: 22,
                                horizontalMargin: 20,
                                columns: [
                                  DataColumn(label: Text(l.date, style: head)),
                                  DataColumn(label: Text(l.ledgerAccount, style: head)),
                                  DataColumn(label: Text(l.type, style: head)),
                                  DataColumn(label: Text(l.category, style: head)),
                                  DataColumn(label: Text(l.amount, style: head), numeric: true),
                                  DataColumn(label: Text(l.note, style: head)),
                                  DataColumn(label: Text(l.status, style: head)),
                                  const DataColumn(label: Text('')),
                                ],
                                rows: rows,
                              ),
                            ),
                          ),
                        ),
                      ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pagePad(context) - 4, vertical: 10),
            child: adaptiveRow(context, children: [
              Text(
                _totalCount == 0
                    ? l.noEntries
                    : l.showingEntries(fmtCount(from), fmtCount(to), fmtCount(_totalCount)),
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const Spacer(),
              WizardPaginationBar(
                page: _page,
                totalCount: _totalCount,
                pageSize: _pageSize,
                onPage: (p) {
                  setState(() => _page = p);
                  _load();
                },
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

// ── Dialogs ───────────────────────────────────────────────────────────────────

Widget _dateField(BuildContext context, DateTime date, ValueChanged<DateTime> onPick) {
  return InkWell(
    onTap: () async {
      final picked = await showWizardDatePicker(context, initial: date, allowFuture: true);
      if (picked != null) onPick(picked);
    },
    child: InputDecorator(
      decoration: InputDecoration(labelText: context.l.date, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
      child: Text(DateFormat('yyyy-MM-dd').format(date)),
    ),
  );
}

class _EntryDialog extends StatefulWidget {
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> categories;
  final List<Store> stores;
  const _EntryDialog({required this.accounts, required this.categories, required this.stores});

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  // One reference per dialog, so pressing Save twice records the entry once.
  final _clientRef = 'portal-${DateTime.now().microsecondsSinceEpoch}';
  String _kind = 'EXPENSE';
  int? _accountId;
  int? _categoryId;
  int? _storeId;
  DateTime _date = DateTime.now();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _reference = TextEditingController();
  String? _accountError;
  String? _amountError;

  @override
  void initState() {
    super.initState();
    if (widget.accounts.length == 1) _accountId = (widget.accounts.first['id'] as num).toInt();
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _reference.dispose();
    super.dispose();
  }

  void _submit() {
    final l = context.l;
    final amount = parseAmount(_amount.text);
    setState(() {
      _accountError = _accountId == null ? l.chooseAccount : null;
      _amountError = (amount == null || amount <= 0) ? l.amountInvalid : null;
    });
    if (_accountError != null || _amountError != null) return;
    Navigator.pop(context, {
      'clientRef': _clientRef,
      'kind': _kind,
      'accountId': _accountId,
      'amount': amount,
      'occurredAt': DateFormat('yyyy-MM-dd').format(_date),
      if (_categoryId != null) 'categoryId': _categoryId,
      if (_storeId != null) 'storeId': _storeId,
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      if (_reference.text.trim().isNotEmpty) 'reference': _reference.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final hasCategory = _kind == 'EXPENSE' || _kind == 'REVENUE';
    final categories = widget.categories.where((c) => c['kind'] == _kind).toList();
    return AlertDialog(
      title: Text(l.addLedgerEntry),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: _kind,
              decoration: InputDecoration(labelText: l.type),
              items: [
                for (final k in const ['EXPENSE', 'REVENUE', 'DEPOSIT', 'WITHDRAWAL'])
                  DropdownMenuItem(value: k, child: Text(ledgerKindLabel(k, l))),
              ],
              onChanged: (v) => setState(() {
                _kind = v ?? _kind;
                _categoryId = null; // a category belongs to one kind
              }),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _accountId,
              decoration: InputDecoration(labelText: l.ledgerAccount, errorText: _accountError),
              items: [
                for (final a in widget.accounts)
                  DropdownMenuItem(value: (a['id'] as num).toInt(), child: Text(treasuryName(a))),
              ],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            const SizedBox(height: 12),
            if (hasCategory) ...[
              DropdownButtonFormField<int?>(
                initialValue: _categoryId,
                decoration: InputDecoration(labelText: l.categoryOptional),
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(l.none)),
                  for (final c in categories)
                    DropdownMenuItem<int?>(value: (c['id'] as num).toInt(), child: Text(treasuryName(c))),
                ],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l.amount, errorText: _amountError),
            ),
            const SizedBox(height: 12),
            _dateField(context, _date, (d) => setState(() => _date = d)),
            if (widget.stores.length > 1) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                initialValue: _storeId,
                decoration: InputDecoration(labelText: l.ledgerBranchOptional),
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(l.none)),
                  for (final s in widget.stores)
                    DropdownMenuItem<int?>(value: s.id, child: Text(s.label(uiLanguage))),
                ],
                onChanged: (v) => setState(() => _storeId = v),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLength: 500,
              decoration: InputDecoration(labelText: l.note, counterText: ''),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reference,
              maxLength: 100,
              decoration: InputDecoration(labelText: l.ledgerReference, counterText: ''),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.save)),
      ],
    );
  }
}

class _TransferDialog extends StatefulWidget {
  final List<Map<String, dynamic>> accounts;
  const _TransferDialog({required this.accounts});

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  int? _from;
  int? _to;
  DateTime _date = DateTime.now();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _accountError;
  String? _amountError;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final l = context.l;
    final amount = parseAmount(_amount.text);
    setState(() {
      _accountError = (_from == null || _to == null)
          ? l.chooseAccount
          : (_from == _to ? l.differentAccounts : null);
      _amountError = (amount == null || amount <= 0) ? l.amountInvalid : null;
    });
    if (_accountError != null || _amountError != null) return;
    Navigator.pop(context, {
      'fromAccountId': _from,
      'toAccountId': _to,
      'amount': amount,
      'occurredAt': DateFormat('yyyy-MM-dd').format(_date),
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    List<DropdownMenuItem<int>> items() => [
          for (final a in widget.accounts)
            DropdownMenuItem(value: (a['id'] as num).toInt(), child: Text(treasuryName(a))),
        ];
    return AlertDialog(
      title: Text(l.transferMoney),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<int>(
              initialValue: _from,
              decoration: InputDecoration(labelText: l.fromAccount),
              items: items(),
              onChanged: (v) => setState(() => _from = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _to,
              decoration: InputDecoration(labelText: l.toAccount, errorText: _accountError),
              items: items(),
              onChanged: (v) => setState(() => _to = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l.amount, errorText: _amountError),
            ),
            const SizedBox(height: 12),
            _dateField(context, _date, (d) => setState(() => _date = d)),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLength: 500,
              decoration: InputDecoration(labelText: l.note, counterText: ''),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.transferMoney)),
      ],
    );
  }
}
