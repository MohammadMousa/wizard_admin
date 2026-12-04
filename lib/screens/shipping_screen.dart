import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../models/shipping_settings.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/locale_format.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/delivery_place_dialog.dart';
import '../widgets/error_dialog.dart';
import '../widgets/framed_card.dart';
import '../widgets/subscription_dialogs.dart' show confirmDialog;
import '../widgets/wizard_filter_controls.dart';

/// How a branch's online orders can be received, and when delivery is free.
/// The server applies these to every price quote and order.
class ShippingScreen extends StatefulWidget {
  const ShippingScreen({super.key});

  @override
  State<ShippingScreen> createState() => _ShippingScreenState();
}

class _ShippingScreenState extends State<ShippingScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<Store> _stores = const [];
  int? _storeId;

  /// As the server has it; the fields below are what is on screen.
  ShippingSettings? _saved;
  bool _pickup = true;
  bool _delivery = true;
  bool _locationRule = false;
  List<DeliveryPlace> _places = [];
  bool _minimumRule = false;
  final _minimum = TextEditingController();

  String get _token => context.read<AuthState>().token ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadBranches());
  }

  @override
  void dispose() {
    _minimum.dispose();
    super.dispose();
  }

  Future<void> _loadBranches() async {
    if (!mounted) return;
    setState(() { _loading = true; _error = null; });
    try {
      final stores = await ApiClient().getStoresForPicker(_token);
      if (!mounted) return;
      _stores = stores;
      if (!stores.any((s) => s.id == _storeId)) _storeId = stores.firstOrNull?.id;
      if (_storeId == null) {
        setState(() => _loading = false);
        return;
      }
      await _load();
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _loading = false; });
    }
  }

  Future<void> _load() async {
    final storeId = _storeId;
    if (!mounted || storeId == null) return;
    setState(() { _loading = true; _error = null; _saved = null; });
    try {
      final settings = await ApiClient().getShippingSettings(_token, storeId);
      // A later branch choice wins over a slower earlier answer.
      if (!mounted || storeId != _storeId) return;
      setState(() {
        _show(settings);
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || storeId != _storeId) return;
      setState(() {
        _error = e.statusCode == 404 ? context.l.shipNotSupported : e.message;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _loading = false; });
    }
  }

  void _show(ShippingSettings s) {
    _saved = s;
    _pickup = s.pickupEnabled;
    _delivery = s.freeShippingEnabled;
    _locationRule = s.locationRuleEnabled;
    _places = [...s.places];
    _minimumRule = s.minimumAmountEnabled;
    final amount = s.minimumAmount;
    _minimum.text = amount == null
        ? ''
        : (amount == amount.roundToDouble() ? '${amount.round()}' : '$amount');
  }

  /// Null when the typed amount is empty or not usable.
  double? get _typedMinimum {
    final text = _minimum.text.trim();
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) return null;
    return double.parse(text);
  }

  ShippingSettings get _onScreen => ShippingSettings(
        pickupEnabled: _pickup,
        freeShippingEnabled: _delivery,
        locationRuleEnabled: _locationRule,
        places: _places,
        minimumAmountEnabled: _minimumRule,
        minimumAmount: _typedMinimum,
      );

  bool get _dirty {
    final saved = _saved;
    if (saved == null) return false;
    // An unusable amount is a change too: it must not be dropped silently.
    if (_typedMinimum == null && _minimum.text.trim().isNotEmpty) return true;
    return '${saved.toJson()}' != '${_onScreen.toJson()}';
  }

  Future<void> _selectBranch(int? id) async {
    if (id == null || id == _storeId) return;
    if (_dirty &&
        !await confirmDialog(context,
            title: context.l.shipUnsavedTitle,
            message: context.l.shipUnsavedBody,
            action: context.l.shipDiscard)) {
      return;
    }
    if (!mounted) return;
    setState(() => _storeId = id);
    await _load();
  }

  Future<void> _save() async {
    final storeId = _storeId;
    if (storeId == null) return;
    final l = context.l;
    final amountText = _minimum.text.trim();
    String? problem;
    if (_locationRule && _places.isEmpty) problem = l.shipErrNoPlaces;
    if (_minimumRule && (_typedMinimum ?? 0) <= 0) problem = l.shipErrMinimum;
    if (amountText.isNotEmpty && _typedMinimum == null) problem = l.shipErrMinimum;
    if (problem != null) {
      await showErrorDialog(context, problem);
      return;
    }
    // Leaving customers no way to receive an order is allowed, but not by accident.
    if (!_pickup &&
        !_delivery &&
        !await confirmDialog(context,
            title: l.shipNoneTitle, message: l.shipNoneBody, action: l.confirm)) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      final saved =
          await ApiClient().saveShippingSettings(_token, storeId, _onScreen.toJson());
      if (!mounted || storeId != _storeId) return;
      setState(() => _show(saved));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l.shipSaved)));
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editPlace([int? index]) async {
    final place = await showDeliveryPlaceDialog(context,
        place: index == null ? null : _places[index],
        // A second place is usually in the same country.
        countryCode: _places.lastOrNull?.countryCode ?? '');
    if (place == null || !mounted) return;
    setState(() {
      if (index == null) {
        _places = [..._places, place];
      } else {
        _places = [..._places]..[index] = place;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = context.l;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.shipping),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                  child: adaptiveRow(context, children: [
                    Text(l.navShipping,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    if (_stores.length > 1)
                      WizardFilterDropdown<int?>(
                        value: _storeId,
                        hint: l.selectBranch,
                        items: [
                          for (final s in _stores)
                            DropdownMenuItem(
                                value: s.id, child: Text(s.label(languageOf(context)))),
                        ],
                        onChanged: _saving ? (_) {} : _selectBranch,
                      ),
                    if (_saved != null) ...[
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: _saving || !_dirty ? null : _save,
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(l.save),
                      ),
                    ],
                  ]),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  Text(_error!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: scheme.error)),
                                  const SizedBox(height: 12),
                                  OutlinedButton(
                                      onPressed: _loadBranches, child: Text(l.retry)),
                                ]),
                              ),
                            )
                          : _storeId == null
                              ? Center(child: Text(l.shipNeedsBranch))
                              : _body(scheme),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SizedBox(
          width: double.infinity,
          child: FramedCard(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
        ),
      );

  Widget _switch(String title, String help, bool value, ValueChanged<bool> changed) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(help),
        value: value,
        onChanged: _saving ? null : (v) => setState(() => changed(v)),
      );

  Widget _body(ColorScheme scheme) {
    final l = context.l;
    final muted = TextStyle(fontSize: 12, color: scheme.outline);
    final currency = currencyLabel(_saved?.currency ?? '', languageOf(context));
    return ListView(
      padding: EdgeInsets.fromLTRB(pagePad(context), 4, pagePad(context), 32),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.shipOnlineOnly, style: muted),
              if (_saved?.configured == false) Text(l.shipNotConfigured, style: muted),
              const SizedBox(height: 12),
              _card([
                _switch(l.shipPickup, l.shipPickupHelp, _pickup, (v) => _pickup = v),
              ]),
              _card([
                _switch(l.shipFree, l.shipFreeHelp, _delivery, (v) => _delivery = v),
                if (_delivery) ...[
                  const Divider(height: 24),
                  if (_locationRule && _minimumRule) Text(l.shipBothRules, style: muted),
                  _switch(l.shipLocationRule, l.shipLocationHelp, _locationRule,
                      (v) => _locationRule = v),
                  if (_locationRule) _placeList(scheme),
                  const Divider(height: 24),
                  _switch(l.shipMinimumRule, l.shipMinimumHelp, _minimumRule,
                      (v) => _minimumRule = v),
                  if (_minimumRule)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: TextField(
                        controller: _minimum,
                        enabled: !_saving,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        textDirection: TextDirection.ltr,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                            labelText: l.shipMinimumAmount, suffixText: currency),
                      ),
                    ),
                ],
              ]),
              if (!_pickup && !_delivery)
                Text(l.shipNoneBody, style: TextStyle(color: scheme.error)),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _placeList(ColorScheme scheme) {
    final l = context.l;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < _places.length; i++)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.place_outlined),
          title: Text(
              '${_places[i].cityNames.map(isolate).join('، ')}  ·  '
              '${isolateLtr(_places[i].countryCode)}'),
          subtitle: Text(_places[i].districtNames.isEmpty
              ? l.shipWholeCity
              : _places[i].districtNames.map(isolate).join('، ')),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: l.edit,
              onPressed: _saving ? null : () => _editPlace(i),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: l.delete,
              // Nothing is gone until Save.
              onPressed: _saving
                  ? null
                  : () => setState(() => _places = [..._places]..removeAt(i)),
            ),
          ]),
        ),
      OutlinedButton.icon(
        icon: const Icon(Icons.add, size: 18),
        label: Text(l.shipAddPlace),
        onPressed: _saving ? null : _editPlace,
      ),
    ]);
  }
}
