import 'package:flutter/material.dart';
import '../utils/locale_format.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/number_format.dart';
import '../utils/purchasing_ui.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/product_search_field.dart';
import 'stocktakes_screen.dart';

/// One stocktake: enter counted quantities, review differences, then apply.
class StocktakeDetailScreen extends StatefulWidget {
  final int stocktakeId;
  const StocktakeDetailScreen({super.key, required this.stocktakeId});

  @override
  State<StocktakeDetailScreen> createState() => _StocktakeDetailScreenState();
}

class _StocktakeDetailScreenState extends State<StocktakeDetailScreen> {
  static const _pageSize = 200;
  static final _wholePattern = RegExp(r'^\d+$');
  static final _decimalPattern = RegExp(r'^\d+(\.\d{1,3})?$');
  static final _dtFmt = DateFormat('yyyy-MM-dd HH:mm');

  Map<String, dynamic>? _st;
  List<Map<String, dynamic>> _items = [];
  String _filter = 'ALL';
  int _page = 0;
  final Map<int, TextEditingController> _ctrls = {};
  final Map<int, String> _original = {}; // text as loaded, to find what changed
  int _pickerKey = 0;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _open => _st?['status'] == 'OPEN';
  bool get _canManage => context.read<AuthState>().hasPermission('MANAGE_INVENTORY');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  static String _plain(dynamic v) {
    if (v == null) return '';
    final d = (v as num).toDouble();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
  }

  List<Map<String, dynamic>> _dirty() {
    final out = <Map<String, dynamic>>[];
    for (final it in _items) {
      final id = (it['productId'] as num).toInt();
      final c = _ctrls[id];
      if (c == null) continue;
      final text = c.text.trim();
      if (text == (_original[id] ?? '')) continue;
      out.add({'productId': id, 'countedQuantity': text.isEmpty ? null : num.parse(text)});
    }
    return out;
  }

  bool _hasUnsaved() => _dirty().isNotEmpty;

  bool _validCounts() {
    for (final it in _items) {
      final id = (it['productId'] as num).toInt();
      final text = (_ctrls[id]?.text ?? '').trim();
      if (text.isEmpty) continue;
      final ok = it['soldByWeight'] == true ? _decimalPattern.hasMatch(text) : _wholePattern.hasMatch(text);
      if (!ok) return false;
    }
    return true;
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
      final d = await ApiClient()
          .getStocktake(token, widget.stocktakeId, filter: _filter, page: _page, size: _pageSize);
      if (!mounted) return;
      setState(() {
        _st = d;
        _items = ((d['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
        for (final c in _ctrls.values) {
          c.dispose();
        }
        _ctrls.clear();
        _original.clear();
        for (final it in _items) {
          final id = (it['productId'] as num).toInt();
          final t = _plain(it['countedQuantity']);
          _original[id] = t;
          _ctrls[id] = TextEditingController(text: t);
        }
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  /// Saves changed counts. Returns false if it could not (an error was shown).
  Future<bool> _saveCounts({bool quiet = false}) async {
    final l = context.l;
    if (!_validCounts()) {
      await showErrorDialog(context, l.stBadCount);
      return false;
    }
    final lines = _dirty();
    if (lines.isEmpty) return true;
    final token = context.read<AuthState>().token;
    if (token == null) return false;
    setState(() => _busy = true);
    try {
      await ApiClient().saveStocktakeCounts(token, widget.stocktakeId, lines);
      if (!mounted) return true;
      if (!quiet) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.stCountsSaved)));
      await _load();
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return false;
      }
      if (mounted) await showErrorDialog(context, e.message);
      return false;
    } catch (e) {
      if (mounted) await showErrorDialog(context, e.toString());
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addProduct(Map<String, dynamic>? p) async {
    if (p == null) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    if (!await _saveCounts(quiet: true)) return;
    try {
      await ApiClient().saveStocktakeCounts(
          token, widget.stocktakeId, [{'productId': (p['id'] as num).toInt(), 'countedQuantity': null}]);
      if (!mounted) return;
      setState(() => _pickerKey++);
      await _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    }
  }

  Future<void> _apply() async {
    final l = context.l;
    if (!await _saveCounts(quiet: true)) return;
    if (!mounted) return;
    var zero = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Text(l.stApplyQ),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.stApplyBody),
              const SizedBox(height: 8),
              RadioListTile<bool>(
                contentPadding: EdgeInsets.zero,
                title: Text(l.stUncountedIgnore),
                value: false,
                groupValue: zero,
                onChanged: (v) => setSt(() => zero = v ?? false),
              ),
              RadioListTile<bool>(
                contentPadding: EdgeInsets.zero,
                title: Text(l.stUncountedZero),
                value: true,
                groupValue: zero,
                onChanged: (v) => setSt(() => zero = v ?? false),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.stApply)),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final r = await ApiClient().applyStocktake(token, widget.stocktakeId, uncountedAsZero: zero);
      if (!mounted) return;
      final changed = (r['result'] as Map?)?['linesChanged'];
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${l.stApplied} ${l.stResult}: ${fmtCount(changed)}')));
      setState(() => _filter = 'DIFFERENCES');
      await _load();
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        _redirectLogin();
        return;
      }
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final l = context.l;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.stCancelQ),
        content: Text(l.stCancelBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.stCancel)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() => _busy = true);
    try {
      await ApiClient().cancelStocktake(token, widget.stocktakeId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.stCancelled)));
      await _load();
    } on ApiException catch (e) {
      if (mounted) await showErrorDialog(context, e.message);
    } catch (e) {
      if (mounted) await showErrorDialog(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _when(dynamic v) {
    try {
      return _dtFmt.format(DateTime.parse('$v').toLocal());
    } catch (_) {
      return '—';
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    final st = _st;
    final summary = st?['summary'] as Map<String, dynamic>?;
    final hasCosts = summary != null && summary.containsKey('surplusValue');
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.stocktakes),
          Expanded(
            child: _error != null
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, style: TextStyle(color: scheme.error)),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _load, child: Text(l.retry)),
                    ]),
                  )
                : st == null
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(
                        padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 100),
                        children: [
                          Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            IconButton(
                                icon: const Icon(Icons.arrow_back),
                                onPressed: () => Navigator.of(context).pop()),
                            Text('${l.navStocktakes} #${st['id']}',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            StocktakeStatusChip(st['status']?.toString()),
                          ]),
                          const SizedBox(height: 12),
                          FramedCard(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${l.place}: ${st['locationName'] ?? '—'}'),
                              Text('${l.createdAtLabel}: ${_when(st['createdAt'])}  ·  ${st['createdBy'] ?? ''}'),
                              if ((st['note'] ?? '').toString().isNotEmpty) Text('${l.note}: ${st['note']}'),
                              if (st['appliedAt'] != null)
                                Text('${l.stAppliedAt}: ${_when(st['appliedAt'])}  ·  ${st['appliedBy'] ?? ''}'),
                              if (summary != null) ...[
                                const SizedBox(height: 8),
                                Wrap(spacing: 24, runSpacing: 4, children: [
                                  Text('${l.stTotalLines}: ${fmtCount(summary['lines'])}'),
                                  Text('${l.stUncounted}: ${fmtCount(summary['uncountedLines'])}'),
                                  Text('${l.stSurplus}: ${fmtCount(summary['surplusLines'])} (${fmtQty(summary['surplusUnits'])})'),
                                  Text('${l.stShortage}: ${fmtCount(summary['shortageLines'])} (${fmtQty(summary['shortageUnits'])})'),
                                  if (hasCosts)
                                    Text('${l.stSurplus}: ${fmtMoney(summary['surplusValue'])}  ·  '
                                        '${l.stShortage}: ${fmtMoney(summary['shortageValue'])}'),
                                ]),
                              ],
                            ]),
                          ),
                          const SizedBox(height: 16),
                          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            SegmentedButton<String>(
                              segments: [
                                ButtonSegment(value: 'ALL', label: Text(l.stFilterAll)),
                                ButtonSegment(value: 'UNCOUNTED', label: Text(l.stFilterUncounted)),
                                ButtonSegment(value: 'DIFFERENCES', label: Text(l.stFilterDiff)),
                              ],
                              selected: {_filter},
                              showSelectedIcon: false,
                              onSelectionChanged: (s) async {
                                if (_open && _hasUnsaved() && !await _saveCounts(quiet: true)) return;
                                setState(() {
                                  _filter = s.first;
                                  _page = 0;
                                });
                                _load();
                              },
                            ),
                            if (_open && _canManage)
                              ProductSearchField(
                                key: ValueKey(_pickerKey),
                                width: 280,
                                hintText: l.stAddProduct,
                                onSearch: (q) async {
                                  final token = context.read<AuthState>().token;
                                  if (token == null) return [];
                                  return ApiClient().getAdminProducts(token, search: q);
                                },
                                labelBuilder: (p) => parseLocalizedName(p['name']),
                                onSelected: _addProduct,
                              ),
                          ]),
                          const SizedBox(height: 12),
                          _grid(scheme, hasCosts),
                          const SizedBox(height: 12),
                          Wrap(spacing: 8, children: [
                            OutlinedButton(
                              onPressed: _page == 0 || _busy
                                  ? null
                                  : () {
                                      setState(() => _page--);
                                      _load();
                                    },
                              child: Text(l.stPrev),
                            ),
                            OutlinedButton(
                              onPressed: _items.length < _pageSize || _busy
                                  ? null
                                  : () {
                                      setState(() => _page++);
                                      _load();
                                    },
                              child: Text(l.stNext),
                            ),
                          ]),
                          if (_open && _canManage) ...[
                            const SizedBox(height: 16),
                            Wrap(spacing: 12, runSpacing: 8, children: [
                              OutlinedButton.icon(
                                icon: const Icon(Icons.save_outlined, size: 18),
                                label: Text(l.stSaveCounts),
                                onPressed: _busy ? null : _saveCounts,
                              ),
                              FilledButton.icon(
                                icon: const Icon(Icons.check_circle_outline, size: 18),
                                label: Text(l.stApply),
                                onPressed: _busy ? null : _apply,
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.cancel_outlined, size: 18),
                                label: Text(l.stCancel),
                                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                                onPressed: _busy ? null : _cancel,
                              ),
                            ]),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _grid(ColorScheme scheme, bool hasCosts) {
    final l = context.l;
    final head = const TextStyle(fontWeight: FontWeight.w600);
    final editable = _open && _canManage;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(children: [
        if (_loading) const LinearProgressIndicator(),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 22,
            columns: [
              DataColumn(label: Text(l.product, style: head)),
              DataColumn(label: Text(l.barcode, style: head)),
              DataColumn(label: Text(l.stExpected, style: head), numeric: true),
              DataColumn(label: Text(l.stCountedQty, style: head)),
              DataColumn(label: Text(l.stDifference, style: head), numeric: true),
              if (hasCosts) DataColumn(label: Text(l.stDiffValue, style: head), numeric: true),
            ],
            rows: [
              for (final it in _items)
                DataRow(cells: [
                  DataCell(Text(productNameFromRow(context, it))),
                  DataCell(Text(isolate('${it['barcode'] ?? ''}'))),
                  DataCell(Text(fmtQty(it['expectedQuantity']))),
                  DataCell(editable
                      ? SizedBox(
                          width: 110,
                          child: TextField(
                            controller: _ctrls[(it['productId'] as num).toInt()],
                            textDirection: TextDirection.ltr,
                            keyboardType: TextInputType.numberWithOptions(decimal: it['soldByWeight'] == true),
                            decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                          ),
                        )
                      : Text(it['countedQuantity'] == null ? '—' : fmtQty(it['countedQuantity']))),
                  DataCell(Text(() {
                    final d = it['difference'];
                    if (d == null) return '—';
                    final n = (d as num).toDouble();
                    return (n > 0 ? '+' : '') + fmtQty(d);
                  }(),
                      style: TextStyle(
                        color: (it['difference'] as num?) == null || (it['difference'] as num) == 0
                            ? null
                            : ((it['difference'] as num) > 0 ? const Color(0xFF2E7D32) : const Color(0xFFC62828)),
                        fontWeight: FontWeight.w600,
                      ))),
                  if (hasCosts) DataCell(Text(it['differenceValue'] == null ? '—' : fmtMoney(it['differenceValue']))),
                ]),
            ],
          ),
        ),
      ]),
    );
  }
}
