import '../widgets/product_stock_levels.dart';
import '../widgets/product_units_section.dart';
import '../widgets/product_digital_section.dart';
import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/product_image.dart';
import '../widgets/resource_picker_modal.dart';
import '../widgets/error_dialog.dart';

class ProductEditScreen extends StatefulWidget {
  /// null = create mode, non-null = edit mode
  final int? productId;
  final String storeSlug;

  /// Create mode only: primary barcode to start with (from Missing Products).
  final String? initialBarcode;

  const ProductEditScreen({
    super.key,
    required this.productId,
    required this.storeSlug,
    this.initialBarcode,
  });

  @override
  State<ProductEditScreen> createState() => _ProductEditScreenState();
}

class _ProductEditScreenState extends State<ProductEditScreen> {
  bool _loading = true;
  bool _saving  = false;
  String? _error;

  final _nameArCtrl   = TextEditingController();
  final _nameEnCtrl   = TextEditingController();
  final _descArCtrl   = TextEditingController();
  final _descEnCtrl   = TextEditingController();
  final _priceCtrl    = TextEditingController();
  final _tagInputCtrl = TextEditingController();
  final _newBarcodeCtrl = TextEditingController();
  final _primaryBarcodeCtrl = TextEditingController();

  int?  _imageResourceId;
  bool  _removeAvatar = false;
  List<int>    _galleryIds = [];
  List<String> _tags       = [];

  int?  _categoryId;
  bool  _active = true;
  bool  _soldByWeight = false;
  List<Map<String, dynamic>> _categories = [];

  String? _primaryBarcode;
  List<Map<String, dynamic>> _alternateBarcodes = [];
  bool _addingBarcode = false;
  bool _barcodeBusy = false;
  String? _barcodeError;

  bool get _isCreate => widget.productId == null;

  @override
  void initState() {
    super.initState();
    if (_isCreate && widget.initialBarcode != null) {
      _primaryBarcodeCtrl.text = widget.initialBarcode!;
    }
    _load();
  }

  @override
  void dispose() {
    _nameArCtrl.dispose();
    _nameEnCtrl.dispose();
    _descArCtrl.dispose();
    _descEnCtrl.dispose();
    _priceCtrl.dispose();
    _tagInputCtrl.dispose();
    _newBarcodeCtrl.dispose();
    _primaryBarcodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      if (_isCreate) {
        // Only need categories
        final cats = (await ApiClient().getReportCategories(token))
            .cast<Map<String, dynamic>>();
        if (!mounted) return;
        setState(() { _categories = cats; _loading = false; });
      } else {
        final results = await Future.wait([
          ApiClient().getProductDetail(widget.productId!, token: token),
          ApiClient().getReportCategories(token),
        ]);
        if (!mounted) return;
        final product  = results[0] as Map<String, dynamic>;
        final cats     = (results[1] as List).cast<Map<String, dynamic>>();
        // Fetched separately — a not-yet-deployed barcodes endpoint (backend
        // notes a container rebuild is required) shouldn't block the rest of
        // the form from loading.
        List<Map<String, dynamic>> barcodes = [];
        try {
          barcodes = await ApiClient().getProductBarcodes(widget.productId!, token: token);
        } catch (_) {}
        if (!mounted) return;
        final price = product['price'];
        setState(() {
          _nameArCtrl.text = _str(product['name'], 'ar');
          _nameEnCtrl.text = _str(product['name'], 'en');
          _descArCtrl.text = _str(product['description'], 'ar');
          _descEnCtrl.text = _str(product['description'], 'en');
          _priceCtrl.text  = price?.toString() ?? '';
          _imageResourceId = product['imageResourceId'] as int?;
          _galleryIds = ((product['imageResourceIds'] as List?)?.cast<int>()) ?? [];
          _tags       = ((product['tags'] as List?)?.cast<String>()) ?? [];
          _categoryId = product['categoryId'] as int?;
          _active     = product['active'] != false;
          _soldByWeight = product['soldByWeight'] == true;
          _categories = cats;
          _primaryBarcode    = product['barcode'] as String?;
          _alternateBarcodes = barcodes.where((b) => b['isPrimary'] != true).toList();
          _loading    = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  String _str(dynamic raw, String lang) {
    if (raw == null) return '';
    if (raw is Map) return raw[lang]?.toString() ?? '';
    return '';
  }

  String _catName(Map<String, dynamic> c) {
    final n = c['name_en'] ?? c['name'] ?? '';
    if (n.toString().startsWith('{')) {
      try {
        final m = Map<String, dynamic>.from(n as Map);
        return m['en'] ?? m['ar'] ?? '';
      } catch (_) {}
    }
    return n.toString();
  }

  Future<void> _pickAvatar() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final result = await showImageSourcePicker(context,
        orgSlug: widget.storeSlug, token: token, entityType: 'product');
    if (result == null || !mounted) return;
    setState(() { _imageResourceId = result.resourceId; _removeAvatar = false; });
  }

  Future<void> _addGalleryImage() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    final result = await showImageSourcePicker(context,
        orgSlug: widget.storeSlug, token: token, entityType: 'product');
    if (result == null || !mounted) return;
    setState(() => _galleryIds.add(result.resourceId));
  }

  void _addTag() {
    final tag = _tagInputCtrl.text.trim();
    if (tag.isEmpty || _tags.contains(tag)) return;
    setState(() { _tags.add(tag); _tagInputCtrl.clear(); });
  }

  Future<void> _refreshBarcodes() async {
    final token = context.read<AuthState>().token;
    if (token == null || widget.productId == null) return;
    final barcodes = await ApiClient().getProductBarcodes(widget.productId!, token: token);
    if (!mounted) return;
    setState(() => _alternateBarcodes = barcodes.where((b) => b['isPrimary'] != true).toList());
  }

  Future<void> _addBarcode() async {
    final barcode = _newBarcodeCtrl.text.trim();
    if (barcode.isEmpty) return;
    // Create mode: no product id yet to attach barcodes to — stage locally
    // and push them to the server right after the product itself is
    // created (see _save()), same pattern _galleryIds already uses.
    if (_isCreate) {
      if (barcode == _primaryBarcodeCtrl.text.trim() ||
          _alternateBarcodes.any((b) => b['barcode'] == barcode)) {
        setState(() => _barcodeError = 'Already added.');
        return;
      }
      setState(() {
        _alternateBarcodes = [..._alternateBarcodes, {'barcode': barcode, 'isPrimary': false}];
        _newBarcodeCtrl.clear();
        _addingBarcode = false;
        _barcodeError = null;
      });
      return;
    }
    final token = context.read<AuthState>().token;
    if (token == null || widget.productId == null) return;
    setState(() { _barcodeBusy = true; _barcodeError = null; });
    try {
      await ApiClient().addProductBarcode(widget.productId!, barcode, token: token);
      await _refreshBarcodes();
      if (!mounted) return;
      _newBarcodeCtrl.clear();
      setState(() { _addingBarcode = false; _barcodeBusy = false; });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _barcodeError = e.statusCode == 409
            ? 'This barcode is already registered to another product.'
            : e.message;
        _barcodeBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _barcodeError = e.toString(); _barcodeBusy = false; });
    }
  }

  Future<void> _removeBarcode(String barcode) async {
    if (_isCreate) {
      setState(() =>
          _alternateBarcodes = _alternateBarcodes.where((b) => b['barcode'] != barcode).toList());
      return;
    }
    final token = context.read<AuthState>().token;
    if (token == null || widget.productId == null) return;
    setState(() => _barcodeBusy = true);
    try {
      await ApiClient().removeProductBarcode(widget.productId!, barcode, token: token);
      await _refreshBarcodes();
      if (!mounted) return;
      setState(() => _barcodeBusy = false);
    } catch (e) {
      if (!mounted) return;
      setState(() { _barcodeError = e.toString(); _barcodeBusy = false; });
    }
  }

  Future<void> _save() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    setState(() { _saving = true; _error = null; });
    final api = ApiClient();
    try {
      final priceVal = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
      final primary = _primaryBarcodeCtrl.text.trim();
      if (_isCreate) {
        if (primary.isEmpty) {
          setState(() { _error = 'Primary barcode is required.'; _saving = false; });
          return;
        }
        if (_alternateBarcodes.any((b) => b['barcode'] == primary)) {
          setState(() { _error = 'Primary barcode is also listed as an additional barcode.'; _saving = false; });
          return;
        }
      }
      final body = <String, dynamic>{
        if (_isCreate) 'barcode': primary,
        'name':        {'ar': _nameArCtrl.text.trim(), 'en': _nameEnCtrl.text.trim()},
        'description': {'ar': _descArCtrl.text.trim(), 'en': _descEnCtrl.text.trim()},
        'price':       priceVal,
        'active':      _active,
        'soldByWeight': _soldByWeight,
        'tags':        _tags,
        if (_categoryId != null) 'categoryId': _categoryId,
        if (_removeAvatar) 'imageResourceId': null
        else if (_imageResourceId != null) 'imageResourceId': _imageResourceId,
      };

      int productId;
      if (_isCreate) {
        productId = await api.createProduct(body, token: token);
        for (final b in _alternateBarcodes) {
          await api.addProductBarcode(productId, b['barcode'].toString(), token: token);
        }
      } else {
        await api.patchProduct(widget.productId!, body, token: token);
        productId = widget.productId!;
      }

      // Sync gallery images
      if (true) {
        final fresh = await api.getProductDetail(productId, token: token);
        if (!mounted) return;
        final serverIds = ((fresh['imageResourceIds'] as List?)?.cast<int>() ?? []).toSet();
        final localIds  = _galleryIds.toSet();
        for (final id in localIds.difference(serverIds)) {
          await api.addProductGalleryImage(productId, id, token: token);
        }
        for (final id in serverIds.difference(localIds)) {
          await api.removeProductGalleryImage(productId, id, token: token);
        }
      }

      if (!mounted) return;
      Navigator.of(context).pop(productId);
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _saving = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      showErrorDialogLater(context, _error!);
      _error = null;
    }
    if (_barcodeError != null) {
      showErrorDialogLater(context, _barcodeError!);
      _barcodeError = null;
    }
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.products),
          Expanded(
            child: Column(
              children: [
                // Header bar
                Container(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 16, pagePad(context), 16),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _isCreate ? 'New Product' : 'Edit Product',
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      if (!_loading)
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          child: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white))
                              : Text(_isCreate ? 'Create' : 'Save'),
                        ),
                    ],
                  ),
                ),
                // Form body
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 640),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Avatar
                                  Center(
                                    child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                      GestureDetector(
                                        onTap: _pickAvatar,
                                        child: CircleAvatar(
                                          radius: 52,
                                          backgroundColor:
                                              scheme.surfaceContainerHighest,
                                          child: ClipOval(
                                            child: (_imageResourceId != null &&
                                                    !_removeAvatar)
                                                ? ProductImage(
                                                    imageResourceId:
                                                        _imageResourceId,
                                                    width: 104,
                                                    height: 104)
                                                : Icon(
                                                    Icons.add_a_photo_outlined,
                                                    size: 36,
                                                    color:
                                                        scheme.onSurfaceVariant),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        bottom: 0,
                                        right: 0,
                                        child: GestureDetector(
                                          onTap: _pickAvatar,
                                          child: CircleAvatar(
                                              radius: 16,
                                              backgroundColor: scheme.primary,
                                              child: Icon(Icons.edit,
                                                  size: 16,
                                                  color: scheme.onPrimary)),
                                        ),
                                      ),
                                      if (_imageResourceId != null &&
                                          !_removeAvatar)
                                        Positioned(
                                          top: -4,
                                          right: -4,
                                          child: GestureDetector(
                                            onTap: () => setState(
                                                () => _removeAvatar = true),
                                            child: CircleAvatar(
                                                radius: 12,
                                                backgroundColor: scheme.error,
                                                child: Icon(Icons.close,
                                                    size: 14,
                                                    color: scheme.onError)),
                                          ),
                                        ),
                                    ]),
                                  ),
                                  const SizedBox(height: 28),

                                  Card(
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: BorderSide(color: scheme.outlineVariant),
                                    ),
                                    child: SwitchListTile(
                                      secondary: const Icon(Icons.scale_outlined),
                                      title: Text(context.l.soldByWeight,
                                          style: const TextStyle(fontWeight: FontWeight.w600)),
                                      subtitle: Text(
                                          _soldByWeight
                                              ? context.l.soldByWeightOn
                                              : context.l.soldByWeightOff,
                                          style: TextStyle(fontSize: 12, color: scheme.outline)),
                                      value: _soldByWeight,
                                      onChanged: (v) => setState(() => _soldByWeight = v),
                                    ),
                                  ),
                                  const SizedBox(height: 12),

                                  // Active toggle
                                  Card(
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: BorderSide(
                                          color: scheme.outlineVariant),
                                    ),
                                    child: SwitchListTile(
                                      title: Text(context.l.enabled,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600)),
                                      subtitle: Text(
                                          _active
                                              ? context.l.visibleOnTerminals
                                              : context.l.hiddenFromTerminals,
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: scheme.outline)),
                                      value: _active,
                                      onChanged: (v) =>
                                          setState(() => _active = v),
                                    ),
                                  ),
                                  const SizedBox(height: 20),

                                  // Gallery
                                  ...[
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(context.l.gallery,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall),
                                        TextButton.icon(
                                          onPressed: _addGalleryImage,
                                          icon: const Icon(
                                              Icons.add_photo_alternate_outlined,
                                              size: 18),
                                          label: Text(context.l.add),
                                        ),
                                      ],
                                    ),
                                    if (_galleryIds.isEmpty)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 12),
                                        child: Text(
                                            'No gallery images yet',
                                            style: TextStyle(
                                                color: scheme.outline,
                                                fontSize: 13)),
                                      )
                                    else
                                      SizedBox(
                                        height: 90,
                                        child: ListView.separated(
                                          scrollDirection: Axis.horizontal,
                                          itemCount: _galleryIds.length,
                                          separatorBuilder: (_, __) =>
                                              const SizedBox(width: 8),
                                          itemBuilder: (_, i) {
                                            final rid = _galleryIds[i];
                                            return Stack(
                                                clipBehavior: Clip.none,
                                                children: [
                                              ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                child: ProductImage(
                                                    imageResourceId: rid,
                                                    width: 80,
                                                    height: 80),
                                              ),
                                              Positioned(
                                                top: -6,
                                                right: -6,
                                                child: GestureDetector(
                                                  onTap: () => setState(() =>
                                                      _galleryIds.removeAt(i)),
                                                  child: CircleAvatar(
                                                      radius: 11,
                                                      backgroundColor:
                                                          scheme.error,
                                                      child: Icon(Icons.close,
                                                          size: 12,
                                                          color:
                                                              scheme.onError)),
                                                ),
                                              ),
                                            ]);
                                          },
                                        ),
                                      ),
                                    const SizedBox(height: 16),
                                  ],

                                  // Category
                                  Text(context.l.category,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall),
                                  const SizedBox(height: 8),
                                  DropdownButtonFormField<int?>(
                                    value: _categoryId,
                                    decoration: const InputDecoration(
                                        isDense: true),
                                    hint: Text(context.l.noCategory),
                                    items: [
                                      DropdownMenuItem(
                                          value: null,
                                          child: Text(context.l.noCategory)),
                                      ..._categories.map((c) =>
                                          DropdownMenuItem(
                                            value: (c['id'] as num).toInt(),
                                            child: Text(_catName(c)),
                                          )),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => _categoryId = v),
                                  ),
                                  const SizedBox(height: 20),

                                  // Price
                                  Text(context.l.price,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _priceCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: InputDecoration(
                                      labelText: context.l.priceSar,
                                      isDense: true,
                                    ),
                                  ),
                                  const SizedBox(height: 20),

                                  // Name
                                  Text(context.l.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _nameArCtrl,
                                    textDirection: TextDirection.rtl,
                                    decoration: InputDecoration(
                                        labelText: context.l.arabicLabel,),
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _nameEnCtrl,
                                    decoration: InputDecoration(
                                        labelText: context.l.englishLabel,),
                                  ),
                                  const SizedBox(height: 20),

                                  // Description
                                  Text(context.l.description,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _descArCtrl,
                                    textDirection: TextDirection.rtl,
                                    maxLines: 3,
                                    decoration: InputDecoration(
                                        labelText: context.l.arabicLabel,
                                        alignLabelWithHint: true),
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _descEnCtrl,
                                    maxLines: 3,
                                    decoration: InputDecoration(
                                        labelText: context.l.englishLabel,
                                        alignLabelWithHint: true),
                                  ),
                                  const SizedBox(height: 20),

                                  // Tags
                                  Text(context.l.tags,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall),
                                  const SizedBox(height: 8),
                                  Row(children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _tagInputCtrl,
                                        onSubmitted: (_) => _addTag(),
                                        decoration: InputDecoration(
                                            labelText: context.l.addTag,
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton.tonal(
                                        onPressed: _addTag,
                                        child: Text(context.l.add)),
                                  ]),
                                  if (_tags.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: _tags
                                            .map((t) => Chip(
                                                  label: Text(t,
                                                      style: const TextStyle(
                                                          fontSize: 12)),
                                                  onDeleted: () => setState(
                                                      () => _tags.remove(t)),
                                                  materialTapTargetSize:
                                                      MaterialTapTargetSize
                                                          .shrinkWrap,
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                ))
                                            .toList(),
                                      ),
                                    ),

                                  const SizedBox(height: 20),
                                  Text(context.l.barcodes,
                                      style:
                                          Theme.of(context).textTheme.titleSmall),
                                  const SizedBox(height: 8),
                                  if (_isCreate) ...[
                                    TextField(
                                      controller: _primaryBarcodeCtrl,
                                      decoration: InputDecoration(
                                          labelText: context.l.primaryBarcodeReq,
                                          isDense: true),
                                    ),
                                    const SizedBox(height: 16),
                                  ],
                                  if (!_isCreate) ...[
                                    Text(context.l.primaryBarcode,
                                        style: TextStyle(
                                            fontSize: 12, color: scheme.outline)),
                                    const SizedBox(height: 4),
                                    InputDecorator(
                                      decoration: const InputDecoration(
                                          isDense: true,
                                          filled: true),
                                      child: Text(_primaryBarcode ?? '—'),
                                    ),
                                    const SizedBox(height: 16),
                                  ],
                                  Text(context.l.additionalBarcodes,
                                      style: TextStyle(
                                          fontSize: 12, color: scheme.outline)),
                                  const SizedBox(height: 8),
                                  if (_alternateBarcodes.isEmpty)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 8),
                                        child: Text(context.l.noAdditionalBarcodes,
                                            style: TextStyle(
                                                color: scheme.outline,
                                                fontSize: 13)),
                                      )
                                    else
                                      ..._alternateBarcodes.map((b) => Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 4),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                    child: Text(
                                                        b['barcode']
                                                            .toString())),
                                                TextButton(
                                                  onPressed: _barcodeBusy
                                                      ? null
                                                      : () => _removeBarcode(
                                                          b['barcode']
                                                              .toString()),
                                                  child: Text(context.l.remove),
                                                ),
                                              ],
                                            ),
                                          )),
                                    const SizedBox(height: 4),
                                    if (_addingBarcode)
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: _newBarcodeCtrl,
                                              autofocus: true,
                                              onSubmitted: (_) => _addBarcode(),
                                              decoration: InputDecoration(
                                                  labelText: context.l.barcode,
                                                  isDense: true),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          FilledButton.tonal(
                                            onPressed:
                                                _barcodeBusy ? null : _addBarcode,
                                            child: _barcodeBusy
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                            strokeWidth: 2))
                                                : Text(context.l.add),
                                          ),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            icon: const Icon(Icons.close),
                                            onPressed: _barcodeBusy
                                                ? null
                                                : () => setState(() {
                                                      _addingBarcode = false;
                                                      _barcodeError = null;
                                                      _newBarcodeCtrl.clear();
                                                    }),
                                          ),
                                        ],
                                      )
                                    else
                                      TextButton.icon(
                                        onPressed: () =>
                                            setState(() => _addingBarcode = true),
                                        icon: const Icon(Icons.add, size: 18),
                                        label: Text(context.l.addBarcode),
                                      ),



                                  const SizedBox(height: 24),
                                  if (_isCreate)
                                    Text(context.l.productUnitsSaveFirst,
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: Theme.of(context).colorScheme.outline))
                                  else
                                    ProductUnitsSection(productId: widget.productId!),
                                  if (!_isCreate &&
                                      context.read<AuthState>().hasPermission('EDIT_PRODUCTS')) ...[
                                    const SizedBox(height: 24),
                                    ProductDigitalSection(productId: widget.productId!),
                                  ],
                                  if (!_isCreate &&
                                      context.read<AuthState>().hasPermission('MANAGE_INVENTORY')) ...[
                                    const SizedBox(height: 24),
                                    ProductStockLevels(productId: widget.productId!),
                                  ],

                                  const SizedBox(height: 40),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
