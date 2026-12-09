import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../widgets/accounting_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/customer_dialogs.dart';
import '../widgets/error_dialog.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Customers who may buy on account: limits, terms, what they owe.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  static const _pageSize = 20;

  final _search = TextEditingController();
  bool? _active;
  bool _owingOnly = false;
  List<Map<String, dynamic>> _items = [];
  int _totalCount = 0;
  int _page = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) return _redirectLogin();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiClient().getCustomers(token, {
        if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
        if (_active != null) 'active': '$_active',
        if (_owingOnly) 'owing': 'true',
        'page': '$_page',
        'size': '$_pageSize',
      });
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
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

  Future<void> _edit({Map<String, dynamic>? existing}) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => CustomerDialog(existing: existing),
    );
    if (body == null || !mounted) return;
    try {
      if (existing == null) {
        await ApiClient().createCustomer(token, body);
      } else {
        await ApiClient().updateCustomer(token, (existing['id'] as num).toInt(), body);
      }
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    }
  }

  Future<void> _toggle(Map<String, dynamic> c) async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      // Only the switch is sent, so nothing else about the customer changes.
      await ApiClient().updateCustomer(token, (c['id'] as num).toInt(), {'active': !(c['active'] == true)});
      if (mounted) _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    }
  }

  Future<void> _statement(Map<String, dynamic> c) async {
    await Navigator.of(context).pushNamed(Routes.customerStatement, arguments: (c['id'] as num).toInt());
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final auth = context.watch<AuthState>();
    final canManage = auth.hasPermission('MANAGE_CUSTOMERS');
    final canView = canManage || auth.hasPermission('VIEW_CUSTOMERS');
    return AccountingPage(
      route: Routes.customers,
      title: l.navCustomerList,
      actions: [
        if (canManage)
          FilledButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: Text(l.newCustomer),
            onPressed: () => _edit(),
          ),
        IconButton(icon: const Icon(Icons.refresh_outlined), tooltip: l.refresh, onPressed: _load),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 240,
              height: 40,
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: l.searchCustomers,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                ),
                onSubmitted: (_) => _refilter(() {}),
              ),
            ),
            WizardFilterDropdown<bool?>(
              value: _active,
              hint: l.selectStatus,
              items: [
                DropdownMenuItem(value: null, child: Text(l.selectStatus)),
                DropdownMenuItem(value: true, child: Text(l.active)),
                DropdownMenuItem(value: false, child: Text(l.inactive)),
              ],
              onChanged: (v) => _refilter(() => _active = v),
            ),
            FilterChip(
              label: Text(l.custOwingOnly),
              selected: _owingOnly,
              onSelected: (v) => _refilter(() => _owingOnly = v),
            ),
          ]),
        ),
        Expanded(child: _table(scheme, canManage, canView)),
      ]),
    );
  }

  Widget _table(ColorScheme scheme, bool canManage, bool canView) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final rows = _items.map((c) {
      final active = c['active'] == true;
      final owed = (c['owed'] as num?) ?? 0;
      final limit = c['creditLimit'] as num?;
      final available = c['available'] as num?;
      return DataRow(cells: [
        DataCell(Text(isolate(customerName(c)), style: const TextStyle(fontWeight: FontWeight.w600))),
        DataCell(Text(isolate('${c['phone'] ?? '—'}'), textDirection: TextDirection.ltr)),
        DataCell(Text(limit == null ? l.custNoCredit : riyalText(limit),
            style: TextStyle(color: limit == null ? scheme.outline : null))),
        DataCell(Text(c['paymentTermsDays'] == null
            ? '—'
            : l.paymentTermsShort(fmtCount(c['paymentTermsDays'])))),
        DataCell(Text(riyalSignedText(owed),
            style: TextStyle(fontWeight: FontWeight.w700, color: owed > 0 ? scheme.error : null))),
        DataCell(Text(available == null ? '—' : riyalText(available))),
        DataCell(Text(active ? l.active : l.inactive,
            style: TextStyle(
                fontWeight: FontWeight.w600, color: active ? const Color(0xFF2E7D32) : scheme.outline))),
        DataCell(PopupMenuButton<String>(
          onSelected: (v) async {
            switch (v) {
              case 'statement':
                _statement(c);
              case 'edit':
                _edit(existing: c);
              case 'pay':
                if (await receiveCustomerPayment(context, c) && mounted) _load();
              case 'adjust':
                if (await adjustCustomerBalance(context, c) && mounted) _load();
              case 'toggle':
                _toggle(c);
            }
          },
          itemBuilder: (_) => [
            if (canView) PopupMenuItem(value: 'statement', child: Text(l.custStatement)),
            if (canManage) ...[
              PopupMenuItem(value: 'pay', child: Text(l.receivePayment)),
              PopupMenuItem(value: 'adjust', child: Text(l.adjustBalance)),
              PopupMenuItem(value: 'edit', child: Text(l.edit)),
              PopupMenuItem(value: 'toggle', child: Text(active ? l.deactivate : l.activate)),
            ],
          ],
        )),
      ]);
    }).toList();

    return AccountingBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
                  ? Center(child: Text(l.noCustomers))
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
                                DataColumn(label: Text(l.name, style: head)),
                                DataColumn(label: Text(l.phone, style: head)),
                                DataColumn(label: Text(l.custCreditLimit, style: head), numeric: true),
                                DataColumn(label: Text(l.paymentTermsDays, style: head)),
                                DataColumn(label: Text(l.custOwed, style: head), numeric: true),
                                DataColumn(label: Text(l.custAvailable, style: head), numeric: true),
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
      ]),
    );
  }
}
