import 'package:flutter/material.dart';

import '../l10n/l10n_ext.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../utils/localized_name.dart';
import '../utils/number_format.dart';
import 'package:provider/provider.dart';

/// The units a product can also be bought in (a carton of 12), active ones only.
/// Empty when it has none, or when they can't be read.
Future<List<Map<String, dynamic>>> activeUnitsOf(BuildContext context, int productId) async {
  final token = context.read<AuthState>().token;
  if (token == null) return const [];
  try {
    final detail = await ApiClient().getProductDetail(productId, token: token);
    return ((detail['units'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .where((u) => u['active'] != false)
        .toList();
  } catch (_) {
    return const [];
  }
}

String unitLabel(Map<String, dynamic> u) =>
    '${nameInUi(u['name'], u['nameAr'])} (×${fmtQty(u['factor'])})';

/// Picks the unit a line's quantity and cost are entered in; null = the base unit.
class LineUnitDropdown extends StatelessWidget {
  final List<Map<String, dynamic>> units;
  final int? value;
  final ValueChanged<int?> onChanged;
  const LineUnitDropdown({super.key, required this.units, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: DropdownButtonFormField<int?>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: context.l.unitLabel, isDense: true),
        items: [
          DropdownMenuItem<int?>(value: null, child: Text(context.l.unitBase, overflow: TextOverflow.ellipsis)),
          for (final u in units)
            DropdownMenuItem<int?>(
                value: (u['id'] as num).toInt(), child: Text(unitLabel(u), overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged,
      ),
    );
  }
}
