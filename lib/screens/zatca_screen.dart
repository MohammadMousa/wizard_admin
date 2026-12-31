import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../utils/number_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';

/// E-invoicing (ZATCA): tax details, signing units and the documents sent.
class ZatcaScreen extends StatefulWidget {
  const ZatcaScreen({super.key});

  @override
  State<ZatcaScreen> createState() => _ZatcaScreenState();
}

class _ZatcaScreenState extends State<ZatcaScreen> {
  bool _loading = true;
  bool _busy = false;
  Map<String, dynamic> _tax = const {};
  List<Map<String, dynamic>> _documents = const [];
  List<Store> _stores = const [];
  String? _status;
  DateTime? _from;
  DateTime? _to;
  int? _storeId;
  final _userC = TextEditingController();
  int _page = 0;
  int _total = 0;
  static const _size = 25;
  Map<String, dynamic> _attention = const {};

  static const _fields = [
    'legalName', 'vatNumber', 'otherId', 'street', 'buildingNumber', 'district', 'city', 'postalCode'
  ];
  final _c = {for (final f in _fields) f: TextEditingController()};
  String _mode = 'NONE';
  String _phase = 'UNKNOWN';
  final _providerC = TextEditingController();

  bool get _platform => context.read<AuthState>().isSuperAdmin;
  String get _token => context.read<AuthState>().token ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _providerC.dispose();
    _userC.dispose();
    super.dispose();
  }

  Future<dynamic> _call(String m, String path, [Object? body]) =>
      ApiClient().zatcaCall(m, path, _token, platform: _platform, body: body);

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final tax = Map<String, dynamic>.from(await _call('GET', '/taxpayer') as Map);
      String d(DateTime x) => x.toIso8601String().substring(0, 10);
      final q = <String, String>{
        'page': '$_page',
        'size': '$_size',
        if (_status != null) 'status': _status!,
        if (_from != null) 'from': d(_from!),
        if (_to != null) 'to': d(_to!),
        if (!_platform && _storeId != null) 'storeId': '$_storeId',
        if (!_platform && _userC.text.trim().isNotEmpty) 'user': _userC.text.trim(),
      };
      final docs = await _call('GET', '/documents?${Uri(queryParameters: q).query}');
      var attention = <String, dynamic>{};
      try {
        attention = Map<String, dynamic>.from(await _call('GET', '/attention') as Map);
      } catch (_) {/* an older server has no summary */}
      List<Store> stores = const [];
      if (!_platform) {
        try {
          stores = await ApiClient().getStoresForPicker(_token);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _tax = tax;
        _documents = ((docs as Map)['documents'] as List).cast<Map<String, dynamic>>();
        _total = (docs['totalCount'] as num?)?.toInt() ?? _documents.length;
        _attention = attention;
        _stores = stores;
        for (final f in _fields) {
          _c[f]!.text = '${tax[f] ?? ''}';
        }
        _mode = '${tax['mode'] ?? 'NONE'}';
        _phase = '${tax['phaseStatus'] ?? 'UNKNOWN'}';
        _providerC.text = '${tax['externalProvider'] ?? ''}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showErrorDialog(context, '$e');
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) await showErrorDialog(context, e is ApiException ? e.message : '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() => _run(() async {
        await _call('PUT', '/taxpayer', {
          'mode': _mode,
          'externalProvider': _providerC.text.trim(),
          'phaseStatus': _phase,
          'environment': 'SANDBOX',
          for (final f in _fields) f: _c[f]!.text.trim(),
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l.zatSaved)));
        }
      });

  Future<void> _addUnit() async {
    final l = context.l;
    final name = TextEditingController();
    var types = '0100';
    int? store;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(l.zatAddUnit),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, maxLength: 120, decoration: InputDecoration(labelText: l.zatUnitName)),
              DropdownButtonFormField<String>(
                initialValue: types,
                decoration: InputDecoration(labelText: l.zatDocTypes),
                items: [
                  DropdownMenuItem(value: '0100', child: Text(l.zatSimplified)),
                  DropdownMenuItem(value: '1000', child: Text(l.zatStandard)),
                  DropdownMenuItem(value: '1100', child: Text(l.zatBoth)),
                ],
                onChanged: (v) => set(() => types = v ?? types),
              ),
              if (_stores.isNotEmpty)
                DropdownButtonFormField<int?>(
                  initialValue: store,
                  decoration: InputDecoration(labelText: l.zatBranch),
                  items: [
                    DropdownMenuItem<int?>(value: null, child: Text(l.zatAllBranches)),
                    for (final s in _stores) DropdownMenuItem<int?>(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (v) => set(() => store = v),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.zatAddUnit)),
          ],
        ),
      ),
    );
    final n = name.text.trim();
    if (ok != true || n.isEmpty) return;
    await _run(() => _call('POST', '/units', {'name': n, 'documentTypes': types, 'storeId': store}));
  }

  Future<void> _onboard(Map<String, dynamic> unit) async {
    final l = context.l;
    final otp = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.zatOnboard),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.zatOtpHelp),
          const SizedBox(height: 12),
          TextField(controller: otp, decoration: InputDecoration(labelText: l.zatOtp)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.zatOnboard)),
        ],
      ),
    );
    final code = otp.text.trim();
    if (ok != true || code.isEmpty) return;
    await _run(() => _call('POST', '/units/${unit['id']}/onboard', {'otp': code}));
  }

  Future<void> _open(Map<String, dynamic> d) async {
    try {
      final full = Map<String, dynamic>.from(await _call('GET', '/documents/${d['id']}') as Map);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _DocumentDialog(
          document: full,
          canSend: full['status'] == 'QUEUED' || full['status'] == 'PENDING',
          send: () async => Map<String, dynamic>.from(
              await _call('POST', '/documents/${d['id']}/send-now') as Map),
          open: (id) => _call('GET', '/documents/$id').then((v) => Map<String, dynamic>.from(v as Map)),
        ),
      );
      if (mounted) await _load();
    } catch (e) {
      if (mounted) await showErrorDialog(context, e is ApiException ? e.message : '$e');
    }
  }

  String _day(dynamic v) => v == null ? '—' : '$v'.replaceFirst('T', ' ').split('.').first;

  Color _statusColor(String s, ColorScheme c) => switch (s) {
        'REPORTED' || 'CLEARED' || 'ONBOARDED' || 'ACTIVE' => Colors.green.shade700,
        'REJECTED' => c.error,
        'QUEUED' || 'PENDING' => Colors.orange.shade800,
        _ => c.outline,
      };

  Widget _field(String key, String label, {bool ltr = false}) => SizedBox(
        width: 260,
        child: TextField(
          controller: _c[key],
          textDirection: ltr ? TextDirection.ltr : null,
          decoration: InputDecoration(labelText: label),
        ),
      );

  Widget _settings() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    return ListView(padding: EdgeInsets.all(pagePad(context)), children: [
      if (!_platform && _tax['featureIncluded'] == false)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(l.zatNoFeature, style: TextStyle(color: scheme.error)),
        ),
      FramedCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 16, runSpacing: 12, children: [
            SizedBox(
              width: 260,
              child: DropdownButtonFormField<String>(
                initialValue: _mode,
                decoration: InputDecoration(labelText: l.zatMode),
                items: [
                  DropdownMenuItem(value: 'NONE', child: Text(l.zatModeNone)),
                  DropdownMenuItem(value: 'WIZARD', child: Text(l.zatModeWizard)),
                  DropdownMenuItem(value: 'EXTERNAL', child: Text(l.zatModeExternal)),
                ],
                onChanged: (v) => setState(() => _mode = v ?? _mode),
              ),
            ),
            if (_mode == 'EXTERNAL')
              SizedBox(
                width: 260,
                child: TextField(
                    controller: _providerC, decoration: InputDecoration(labelText: l.zatProvider)),
              ),
            SizedBox(
              width: 260,
              child: DropdownButtonFormField<String>(
                initialValue: _phase,
                decoration: InputDecoration(labelText: l.zatPhase),
                items: const [
                  DropdownMenuItem(value: 'UNKNOWN', child: Text('—')),
                  DropdownMenuItem(value: 'PHASE_1', child: Text('1')),
                  DropdownMenuItem(value: 'PHASE_2', child: Text('2')),
                ],
                onChanged: (v) => setState(() => _phase = v ?? _phase),
              ),
            ),
            _field('legalName', l.zatLegalName),
            _field('vatNumber', l.zatVat, ltr: true),
            _field('otherId', l.zatCr, ltr: true),
            _field('street', l.zatStreet),
            _field('buildingNumber', l.zatBuilding, ltr: true),
            _field('district', l.zatDistrict),
            _field('city', l.zatCity),
            _field('postalCode', l.zatPostal, ltr: true),
          ]),
          const SizedBox(height: 8),
          Text(l.zatSandboxNote, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : _save, child: Text(l.save)),
        ]),
      ),
    ]);
  }

  Widget _units() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final units = ((_tax['units'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final configured = _tax['configured'] == true;
    return ListView(padding: EdgeInsets.all(pagePad(context)), children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: Text(l.zatAddUnit),
          onPressed: _busy || !configured ? null : _addUnit,
        ),
      ),
      if (!configured)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(l.zatSaveFirst, style: TextStyle(color: scheme.outline))),
      const SizedBox(height: 12),
      for (final u in units)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: FramedCard(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                      '${_stores.where((s) => s.id == u['storeId']).firstOrNull?.name ?? l.zatAllBranches}'
                      '  ·  ${switch ('${u['documentTypes']}') { '0100' => l.zatSimplified, '1000' => l.zatStandard, _ => l.zatBoth }}'
                      '  ·  ${l.zatExpires}: ${_day(u['expiresAt'])}',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  if ('${u['lastError'] ?? ''}'.isNotEmpty)
                    Text('${u['lastError']}', style: TextStyle(fontSize: 12, color: scheme.error)),
                ]),
              ),
              Chip(
                  label: Text('${u['status']}',
                      style: TextStyle(color: _statusColor('${u['status']}', scheme)))),
              const SizedBox(width: 8),
              OutlinedButton(
                  onPressed: _busy ? null : () => _onboard(u),
                  child: Text(u['onboardedAt'] == null ? l.zatOnboard : l.zatRenew)),
            ]),
          ),
        ),
    ]);
  }

  Widget _invoices() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    const statuses = ['QUEUED', 'PENDING', 'REPORTED', 'CLEARED', 'REJECTED', 'SKIPPED'];
    return ListView(padding: EdgeInsets.all(pagePad(context)), children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        ChoiceChip(
            label: Text(l.all),
            selected: _status == null,
            onSelected: (_) {
              _status = null;
              _page = 0;
              _load();
            }),
        for (final s in statuses)
          ChoiceChip(
              label: Text(s),
              selected: _status == s,
              onSelected: (_) {
                _status = s;
                _page = 0;
                _load();
              }),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.date_range_outlined, size: 18),
          label: Text(_from == null && _to == null
              ? l.zatDates
              : '${_from?.toIso8601String().substring(0, 10) ?? '…'} → ${_to?.toIso8601String().substring(0, 10) ?? '…'}'),
          onPressed: () async {
            final r = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2023),
                lastDate: DateTime.now().add(const Duration(days: 1)));
            if (r == null) return;
            _from = r.start;
            _to = r.end;
            _page = 0;
            _load();
          },
        ),
        if (_from != null || _to != null)
          IconButton(
              icon: const Icon(Icons.clear, size: 18),
              onPressed: () {
                _from = _to = null;
                _page = 0;
                _load();
              }),
        if (!_platform && _stores.isNotEmpty)
          SizedBox(
            width: 200,
            child: DropdownButtonFormField<int?>(
              initialValue: _storeId,
              decoration: InputDecoration(labelText: l.zatBranch, isDense: true),
              items: [
                DropdownMenuItem<int?>(value: null, child: Text(l.zatAllBranches)),
                for (final st in _stores) DropdownMenuItem<int?>(value: st.id, child: Text(st.name)),
              ],
              onChanged: (v) {
                _storeId = v;
                _page = 0;
                _load();
              },
            ),
          ),
        if (!_platform)
          SizedBox(
            width: 200,
            child: TextField(
              controller: _userC,
              decoration: InputDecoration(labelText: l.zatUser, isDense: true),
              onSubmitted: (_) {
                _page = 0;
                _load();
              },
            ),
          ),
      ]),
      const SizedBox(height: 12),
      if (_documents.isEmpty) Text(l.zatNoDocuments, style: TextStyle(color: scheme.outline)),
      for (final d in _documents)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
           onTap: () => _open(d),
           child: FramedCard(
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                      '${d['number'] ?? '#${d['sourceId']}'}  ·  '
                      '${d['type'] == 'CREDIT_NOTE' ? l.zatCreditNote : l.zatInvoice}'
                      '${d['profile'] == null ? '' : '  ·  ${d['profile']}'}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                      [
                        _day(d['createdAt']),
                        if (d['storeName'] != null) '${d['storeName']}',
                        if (d['user'] != null) '${d['user']}',
                        if (d['amount'] != null) moneyText(d['amount'], '${d['currency'] ?? 'SAR'}', languageOf(context)),
                      ].join('  ·  '),
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  if ('${d['message'] ?? ''}'.isNotEmpty)
                    Text('${d['message']}', style: TextStyle(fontSize: 12, color: scheme.error)),
                ]),
              ),
              Chip(
                  label: Text('${d['status']}',
                      style: TextStyle(color: _statusColor('${d['status']}', scheme)))),
            ]),
          ),
          ),
        ),
      if (_total > _size)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              icon: const Icon(Icons.chevron_left),
              onPressed: _page == 0
                  ? null
                  : () {
                      _page--;
                      _load();
                    }),
          Text('${fmtCount(_page + 1)} / ${fmtCount((_total / _size).ceil())}'),
          IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: (_page + 1) * _size >= _total
                  ? null
                  : () {
                      _page++;
                      _load();
                    }),
        ]),
    ]);
  }

  /// What needs a person: shown above the tabs only when there is something.
  Widget _attentionBar() {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    int n(String k) => (_attention[k] as num?)?.toInt() ?? 0;
    Widget chip(String text, {VoidCallback? onTap}) => ActionChip(
          avatar: Icon(Icons.warning_amber_rounded, size: 18, color: scheme.error),
          label: Text(text),
          onPressed: onTap,
        );
    final items = [
      if (n('rejected') > 0)
        chip(l.zatAttRejected(n('rejected')), onTap: () {
          _status = 'REJECTED';
          _page = 0;
          _load();
        }),
      if (n('waitingTooLong') > 0) chip(l.zatAttWaiting(n("waitingTooLong"), n("waitingHours"))),
      if (n('unitsWithErrors') > 0) chip(l.zatAttUnits(n('unitsWithErrors'))),
      if (n('certificatesExpiringSoon') > 0)
        chip(l.zatAttCerts(n('certificatesExpiringSoon'), n('expiringWithinDays'))),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(pagePad(context), 12, pagePad(context), 0),
      child: Wrap(spacing: 8, runSpacing: 8, children: items),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const AdminSidebar(currentRoute: Routes.zatca),
        Expanded(
          child: DefaultTabController(
            length: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 0),
                child: Row(children: [
                  Text(l.navZatca,
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  IconButton(
                      icon: const Icon(Icons.refresh_outlined),
                      tooltip: l.refresh,
                      onPressed: _loading ? null : _load),
                ]),
              ),
              _attentionBar(),
              TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
                Tab(text: l.zatTabInvoices),
                Tab(text: l.zatTabUnits),
                Tab(text: l.zatTabSettings),
              ]),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(children: [_invoices(), _units(), _settings()]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _DocumentDialog extends StatefulWidget {
  final Map<String, dynamic> document;
  final bool canSend;
  final Future<Map<String, dynamic>> Function() send;
  final Future<Map<String, dynamic>> Function(Object id) open;
  const _DocumentDialog(
      {required this.document, required this.canSend, required this.send, required this.open});

  @override
  State<_DocumentDialog> createState() => _DocumentDialogState();
}

class _DocumentDialogState extends State<_DocumentDialog> {
  late Map<String, dynamic> _d = widget.document;
  bool _busy = false;

  List<Map<String, dynamic>> _list(String k) =>
      ((_d[k] as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> _sendNow() async {
    setState(() => _busy = true);
    try {
      final r = await widget.send();
      if (mounted) setState(() => _d = r);
    } catch (e) {
      if (mounted) await showErrorDialog(context, e is ApiException ? e.message : '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _goTo(Object id) async {
    try {
      final r = await widget.open(id);
      if (mounted) setState(() => _d = r);
    } catch (e) {
      if (mounted) await showErrorDialog(context, e is ApiException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final status = '${_d['status']}';
    final qr = '${_d['qr'] ?? ''}';
    final xml = '${_d['xml'] ?? ''}';
    Widget messages(List<Map<String, dynamic>> m, Color color) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final x in m)
              Text('${x['code'] ?? ''} ${x['text'] ?? ''}'.trim(),
                  style: TextStyle(fontSize: 12, color: color)),
          ],
        );
    return AlertDialog(
      title: Text('${_d['number'] ?? '#${_d['sourceId']}'}'),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 12, children: [
              Chip(label: Text(status)),
              Text(
                  [
                    '${_d['type'] == 'CREDIT_NOTE' ? l.zatCreditNote : l.zatInvoice}',
                    if (_d['storeName'] != null) '${_d['storeName']}',
                    if (_d['user'] != null) '${_d['user']}',
                    if (_d['amount'] != null) moneyText(_d['amount'], '${_d['currency'] ?? 'SAR'}', languageOf(context)),
                  ].join('  ·  '),
                  style: small),
            ]),
            if ('${_d['message'] ?? ''}'.isNotEmpty)
              Text('${_d['message']}', style: TextStyle(color: scheme.error)),
            if (_list('errors').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(l.zatErrors, style: const TextStyle(fontWeight: FontWeight.w700)),
              messages(_list('errors'), scheme.error),
            ],
            if (_list('warnings').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(l.zatWarnings, style: const TextStyle(fontWeight: FontWeight.w700)),
              messages(_list('warnings'), Colors.orange.shade800),
            ],
            if (qr.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(l.zatQr, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(8),
                child: QrImageView(data: qr, size: 160),
              ),
            ],
            const SizedBox(height: 12),
            Text(l.zatAttempts, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (_list('attempts').isEmpty) Text('—', style: small),
            for (final a in _list('attempts'))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                      '#${a['revision']}  ·  ${'${a['attemptedAt'] ?? ''}'.replaceFirst('T', ' ').split('.').first}'
                      '  ·  HTTP ${a['httpStatus'] ?? '—'}  ·  ${a['outcome'] ?? ''}',
                      style: small),
                  messages(((a['messages'] as List?) ?? const []).cast<Map<String, dynamic>>(),
                      scheme.onSurface),
                ]),
              ),
            if (_list('linked').isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(l.zatLinked, style: const TextStyle(fontWeight: FontWeight.w700)),
              Wrap(spacing: 8, children: [
                for (final k in _list('linked'))
                  ActionChip(
                    label: Text(
                        '${k['type'] == 'CREDIT_NOTE' ? l.zatCreditNote : l.zatInvoice} ${k['number'] ?? ''} · ${k['status']}'),
                    onPressed: () => _goTo(k['id'] as Object),
                  ),
              ]),
            ],
          ]),
        ),
      ),
      actions: [
        if (widget.canSend && (status == 'QUEUED' || status == 'PENDING'))
          FilledButton(onPressed: _busy ? null : _sendNow, child: Text(l.zatSendNow)),
        if (xml.isNotEmpty)
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: xml));
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.zatXmlCopied)));
            },
            child: Text(l.zatCopyXml),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.close)),
      ],
    );
  }
}
