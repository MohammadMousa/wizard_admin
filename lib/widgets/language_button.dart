import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../state/locale_state.dart';

/// Switches between Arabic and English on the spot, for screens with no top bar.
class LanguageButton extends StatelessWidget {
  final Color? color;
  const LanguageButton({super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final arabic = context.watch<LocaleState>().isArabic;
    final l = context.l;
    return TextButton.icon(
      onPressed: () => context.read<LocaleState>().toggle(),
      style: TextButton.styleFrom(foregroundColor: color),
      icon: const Icon(Icons.translate, size: 18),
      label: Text(arabic ? l.languageEnglish : l.languageArabic),
    );
  }
}
