import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../theme/company_themes.dart';
import 'error_dialog.dart';
import 'framed_card.dart';

/// The company's theme and menu layout, in Organization Settings.
class AppearanceCard extends StatefulWidget {
  const AppearanceCard({super.key});

  @override
  State<AppearanceCard> createState() => _AppearanceCardState();
}

class _AppearanceCardState extends State<AppearanceCard> {
  bool _loading = true;
  bool _failed = false;
  bool _saving = false;
  String? _theme;
  ThemeMode? _mode;
  String _layout = navLayouts.first;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final token = context.read<AuthState>().token;
    if (token == null) return;
    try {
      final a = await ApiClient().getAppearance(token);
      if (!mounted) return;
      final read = readThemeKey(a['themeKey'] as String?);
      setState(() {
        _theme = read.theme?.key;
        _mode = read.mode;
        _layout = navLayouts.contains(a['navLayout']) ? a['navLayout'] as String : navLayouts.first;
        _loading = false;
        _failed = false;
      });
    } catch (e) {
      if (!mounted || context.read<AuthState>().token == null) return;
      setState(() { _loading = false; _failed = true; });
      showErrorDialogLater(context, '$e');
    }
  }

  Future<void> _save() async {
    final auth = context.read<AuthState>();
    final key = _theme == null
        ? null
        : _mode == null ? _theme : '$_theme-${_mode == ThemeMode.dark ? 'dark' : 'light'}';
    setState(() => _saving = true);
    try {
      await ApiClient().saveAppearance(auth.token ?? '', themeKey: key, navLayout: _layout);
      auth.setAppearance(key, _layout);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l.apSaved)));
      }
    } catch (e) {
      if (mounted) await showErrorDialog(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _themeName(String key) {
    final l = context.l;
    return switch (key) {
      'classic' => l.apClassic,
      'midnight' => l.apMidnight,
      'ocean' => l.apOcean,
      'forest' => l.apForest,
      'sand' => l.apSand,
      'rose' => l.apRose,
      _ => key,
    };
  }

  Widget _swatch(Color top, Color accent) => Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(color: top, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: CircleAvatar(radius: 4, backgroundColor: accent),
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final scheme = Theme.of(context).colorScheme;
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text(text, style: TextStyle(fontSize: 12, color: scheme.outline)),
        );
    Widget choice(String label, bool selected, VoidCallback pick, {Widget? avatar}) => ChoiceChip(
          label: Text(label),
          avatar: avatar,
          showCheckmark: avatar == null,
          selected: selected,
          onSelected: _saving ? null : (_) => setState(pick),
        );
    return SizedBox(
      width: double.infinity,
      child: FramedCard(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.apTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          Text(l.apHelp, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          if (_loading)
            const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())
          else if (_failed)
            TextButton(onPressed: _load, child: Text(l.retry))
          else ...[
            heading(l.apTheme),
            Wrap(spacing: 8, runSpacing: 8, children: [
              choice('Wizard', _theme == null, () => _theme = null),
              for (final t in CompanyTheme.all)
                choice(_themeName(t.key), _theme == t.key, () => _theme = t.key,
                    avatar: _swatch(t.ink, t.accent)),
            ]),
            if (_theme != null) ...[
              heading(l.apMode),
              Wrap(spacing: 8, runSpacing: 8, children: [
                choice(l.apModeUser, _mode == null, () => _mode = null),
                choice(l.apModeLight, _mode == ThemeMode.light, () => _mode = ThemeMode.light),
                choice(l.apModeDark, _mode == ThemeMode.dark, () => _mode = ThemeMode.dark),
              ]),
            ],
            heading(l.apLayout),
            Wrap(spacing: 8, runSpacing: 8, children: [
              choice(l.apTop, _layout == 'top', () => _layout = 'top'),
              choice(l.apSidebar, _layout == 'sidebar', () => _layout = 'sidebar'),
              choice(l.apRail, _layout == 'rail', () => _layout = 'rail'),
            ]),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(l.save),
            ),
          ],
        ]),
      ),
    );
  }
}
