import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../models/shipping_settings.dart';
import 'error_dialog.dart';

/// "Cairo, القاهرة" -> two spellings. Commas (either alphabet) or new lines.
List<String> splitNames(String raw) {
  final seen = <String>{};
  return [
    for (final part in raw.split(RegExp(r'[,،\n]')))
      if (part.trim().isNotEmpty && seen.add(part.trim().toLowerCase()))
        part.trim().replaceAll(RegExp(r'\s+'), ' '),
  ];
}

/// A new place, or an edit of [place]. Null when cancelled.
Future<DeliveryPlace?> showDeliveryPlaceDialog(BuildContext context,
    {DeliveryPlace? place, String countryCode = ''}) {
  return showDialog<DeliveryPlace>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DeliveryPlaceDialog(place: place, countryCode: countryCode),
  );
}

class _DeliveryPlaceDialog extends StatefulWidget {
  final DeliveryPlace? place;
  final String countryCode;
  const _DeliveryPlaceDialog({this.place, required this.countryCode});

  @override
  State<_DeliveryPlaceDialog> createState() => _DeliveryPlaceDialogState();
}

class _DeliveryPlaceDialogState extends State<_DeliveryPlaceDialog> {
  late final _country =
      TextEditingController(text: widget.place?.countryCode ?? widget.countryCode);
  late final _cities = TextEditingController(text: widget.place?.cityNames.join('، ') ?? '');
  late final _districts =
      TextEditingController(text: widget.place?.districtNames.join('، ') ?? '');

  @override
  void dispose() {
    _country.dispose();
    _cities.dispose();
    _districts.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    final country = _country.text.trim().toUpperCase();
    final cities = splitNames(_cities.text);
    String? problem;
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(country)) problem = context.l.shipErrCountry;
    if (problem == null && cities.isEmpty) problem = context.l.shipErrCity;
    if (problem != null) {
      await showErrorDialog(context, problem);
      return;
    }
    if (!mounted) return;
    Navigator.pop(
        context,
        DeliveryPlace(
            countryCode: country,
            cityNames: cities,
            districtNames: splitNames(_districts.text)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return AlertDialog(
      title: Text(widget.place == null ? l.shipAddPlace : l.shipEditPlace),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 4),
            TextField(
              controller: _country,
              textDirection: TextDirection.ltr,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                  labelText: l.shipCountry, helperText: l.shipCountryHelp, helperMaxLines: 2),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _cities,
              decoration: InputDecoration(
                  labelText: l.shipCityNames, helperText: l.shipCityHelp, helperMaxLines: 3),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _districts,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                  labelText: l.shipDistrictNames,
                  helperText: l.shipDistrictHelp,
                  helperMaxLines: 3),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _done, child: Text(l.ok)),
      ],
    );
  }
}
