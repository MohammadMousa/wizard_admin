import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/number_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/product_search_field.dart';
import '../widgets/wizard_date_picker.dart';
import '../widgets/wizard_filter_controls.dart';
import '../widgets/wizard_pagination_bar.dart';

/// Stock history: every change to a stock place's quantity, newest first.
class InventoryMovementsScreen extends StatefulWidget {
  const InventoryMovementsScreen({super.key});

  @override
  State<InventoryMovementsScreen> createState() => _InventoryMovementsScreenState();
}

class _InventoryMovementsScreenState extends State<InventoryMovementsScreen> {
  static const _types = [
    'SALE', 'WASTE', 'VISIT_TRANSFER', 'VISIT_RETURN', 'OPENING', 'ADJUSTMENT',
    'TRANSFER_OUT', 'TRANSFER_IN', 'TRANSFER_SHORTAGE', 'TRANSFER_CANCEL',
    'PURCHASE_RECEIPT', 'SUPPLIER_RETURN', 'CUSTOMER_RETURN',
  ];
  static final _dateFmt = DateFormat('yyyy-MM-dd');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');
  static const _pageSize = 20;

  int? _locationId;
  int? _productId;
  String? _type;
  DateTimeRange? _range;

  List<Map<String, dynamic>> _locations = [];
  List<Map<String, dynamic>> _items = [];
  int _totalCount = 0;
  int _page = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  Future<void> _init() async {
    final token = context.read<AuthState>().token;
    if (token == null) {
      _redirectLogin();
      return;
    }
    try {
      final locations = await ApiClient().getInventoryLocations(token);
      if (mounted) setState(() => _locations = locations);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
    } catch (_) {}
    await _load();
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) {
      _redirectLogin();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiClient().getInventoryMovements(
        token,
        locationId: _locationId,
        productId: _productId,
        type: _type,
        from: _range == null ? null : _dateFmt.format(_range!.start),
        to: _range == null ? null : _dateFmt.format(_range!.end),
        page: _page,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _items = ((data['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        _totalCount = (data['totalCount'] as num?)?.toInt() ?? 0;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  String _typeLabel(String? t) {
    final l = context.l;
    return switch (t) {
      'SALE' => l.moveSale,
      'WASTE' => l.moveWaste,
      'VISIT_TRANSFER' => l.moveVisitTransfer,
      'VISIT_RETURN' => l.moveVisitReturn,
      'OPENING' => l.moveOpening,
      'ADJUSTMENT' => l.moveAdjustment,
      'PURCHASE_RECEIPT' => l.moveReceipt,
      'SUPPLIER_RETURN' => l.moveSupplierReturn,
      'CUSTOMER_RETURN' => l.moveCustomerReturn,
      'TRANSFER_OUT' => l.moveTransferOut,
      'TRANSFER_IN' => l.moveTransferIn,
      'TRANSFER_SHORTAGE' => l.moveTransferShortage,
      'TRANSFER_CANCEL' => l.moveTransferCancel,
      _ => t ?? '—',
    };
  }

  String _placeLabel(Map<String, dynamic> p) =>
      parseLocalizedName(p['display_name'], fallback: p['name']?.toString() ?? '—') +
      (p['kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : '');

  Future<void> _pickRange() async {
    final r = await showWizardDateRangePicker(context, initial: _range);
    if (r != null) {
      setState(() {
        _range = r;
        _page = 0;
      });
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canEnter = context.watch<AuthState>().hasPermission('MANAGE_INVENTORY');
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.inventoryMovements),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 20, pagePad(context), 0),
                  child: adaptiveRow(
                    context,
                    children: [
                      Text(context.l.stockMovements,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (canEnter)
                        FilledButton.icon(
                          icon: const Icon(Icons.playlist_add_outlined, size: 18),
                          label: Text(context.l.addStockEntry),
                          onPressed: () => Navigator.of(context)
                              .pushNamed(Routes.inventoryAdjust)
                              .then((_) => _load()),
                        ),
                      IconButton(
                          icon: const Icon(Icons.refresh_outlined),
                          tooltip: context.l.refresh,
                          onPressed: _load),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      WizardFilterDropdown<int?>(
                        value: _locationId,
                        hint: context.l.selectPlace,
                        items: [
                          DropdownMenuItem(value: null, child: Text(context.l.selectPlace)),
                          ..._locations.map((p) => DropdownMenuItem(
                                value: (p['location_id'] as num).toInt(),
                                child: Text(_placeLabel(p)),
                              )),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _locationId = v;
                            _page = 0;
                          });
                          _load();
                        },
                      ),
                      WizardFilterDropdown<String?>(
                        value: _type,
                        hint: context.l.selectType,
                        items: [
                          DropdownMenuItem(value: null, child: Text(context.l.selectType)),
                          ..._types.map((t) => DropdownMenuItem(value: t, child: Text(_typeLabel(t)))),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _type = v;
                            _page = 0;
                          });
                          _load();
                        },
                      ),
                      WizardFilterDateRange(
                        range: _range,
                        onTap: _pickRange,
                        onClear: () {
                          setState(() {
                            _range = null;
                            _page = 0;
                          });
                          _load();
                        },
                      ),
                      ProductSearchField(
                        hintText: context.l.searchProduct,
                        onSearch: (q) async {
                          final token = context.read<AuthState>().token;
                          if (token == null) return [];
                          return ApiClient().getAdminProducts(token, search: q);
                        },
                        labelBuilder: (p) => parseLocalizedName(p['name']),
                        onSelected: (p) {
                          setState(() {
                            _productId = p == null ? null : (p['id'] as num).toInt();
                            _page = 0;
                          });
                          _load();
                        },
                      ),
                    ],
                  ),
                ),
                Expanded(child: _table(scheme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _table(ColorScheme scheme) {
    final from = _page * _pageSize + 1;
    final to = ((_page + 1) * _pageSize).clamp(0, _totalCount);
    final head = const TextStyle(fontWeight: FontWeight.w600);
    return Container(
      margin: EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 24),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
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
                      FilledButton(onPressed: _load, child: Text(context.l.retry)),
                    ]),
                  )
                : LayoutBuilder(
                    builder: (_, c) => SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: c.maxWidth),
                        child: SingleChildScrollView(
                          child: DataTable(
                            columnSpacing: 18,
                            horizontalMargin: 20,
                            columns: [
                              DataColumn(label: Text(context.l.date, style: head)),
                              DataColumn(label: Text(context.l.place, style: head)),
                              DataColumn(label: Text(context.l.product, style: head)),
                              DataColumn(label: Text(context.l.change, style: head), numeric: true),
                              DataColumn(label: Text(context.l.type, style: head)),
                              DataColumn(label: Text(context.l.reference, style: head)),
                              DataColumn(label: Text(context.l.byUser, style: head)),
                              DataColumn(label: Text(context.l.note, style: head)),
                            ],
                            rows: _items.map(_row).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pagePad(context) - 4, vertical: 10),
            child: adaptiveRow(
              context,
              children: [
                Text(
                  _totalCount == 0
                      ? context.l.noEntries
                      : context.l.showingEntries(fmtCount(from), fmtCount(to), fmtCount(_totalCount)),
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
              ],
            ),
          ),
        ],
      ),
    );
  }

  DataRow _row(Map<String, dynamic> r) {
    final change = (r['quantity_change'] as num?) ?? 0;
    final color = change < 0 ? const Color(0xFFC62828) : const Color(0xFF2E7D32);
    DateTime? when;
    try {
      when = DateTime.parse('${r['created_at']}').toLocal();
    } catch (_) {}
    final ref = [if (r['ref_type'] != null) '${r['ref_type']}', if (r['ref_id'] != null) '${r['ref_id']}'].join(' #');
    Widget cell(String t, double w) =>
        SizedBox(width: w, child: Text(t, overflow: TextOverflow.ellipsis));
    return DataRow(cells: [
      DataCell(Text(when == null ? '${r['created_at'] ?? '—'}' : _dtFmt.format(when))),
      DataCell(cell(
          parseLocalizedName(r['location_display_name'], fallback: r['location_name']?.toString() ?? '—') +
              (r['location_kind'] == 'WAREHOUSE' ? '  (${context.l.warehouse})' : ''),
          170)),
      DataCell(cell(parseLocalizedName(r['product_name'], fallback: '—'), 180)),
      DataCell(Text('${change > 0 ? '+' : ''}${fmtQty(change)}',
          style: TextStyle(color: color, fontWeight: FontWeight.w600))),
      DataCell(Text(_typeLabel(r['type']?.toString()))),
      DataCell(cell(ref.isEmpty ? '—' : ref, 140)),
      DataCell(cell('${r['user_name'] ?? '—'}', 110)),
      DataCell(cell('${r['note'] ?? ''}', 160)),
    ]);
  }
}
