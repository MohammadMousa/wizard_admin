import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_ext.dart';
import '../state/auth_state.dart';
import '../theme/brand.dart';
import 'nav_model.dart';

bool _paletteOpen = false;

/// Ctrl/Cmd+K: jump to any page the signed-in user is allowed to open.
Future<void> showCommandPalette(BuildContext context) async {
  if (_paletteOpen) return;
  _paletteOpen = true;
  final navigator = Navigator.of(context);
  final nav = buildNav(context.read<AuthState>(), AppLocalizations.of(context));
  final entries = [
    for (final w in nav)
      for (final p in w.pages) (page: p, workspace: w.label),
  ];
  try {
    final route = await showDialog<String>(
      context: context,
      barrierColor: const Color(0x8C150C20),
      builder: (_) => _Palette(entries: entries),
    );
    if (route != null) navigator.pushReplacementNamed(route);
  } finally {
    _paletteOpen = false;
  }
}

typedef _Entry = ({NavPage page, String workspace});

class _Palette extends StatefulWidget {
  final List<_Entry> entries;
  const _Palette({required this.entries});

  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  String _query = '';
  int _active = 0;

  List<_Entry> get _matches {
    final q = _query.trim().toLowerCase();
    return [
      for (final e in widget.entries)
        if (q.isEmpty || e.page.label.toLowerCase().contains(q) || e.workspace.toLowerCase().contains(q)) e,
    ];
  }

  void _move(int by) {
    final n = _matches.length;
    if (n > 0) setState(() => _active = (_active + by + n) % n);
  }

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    final matches = _matches;
    return Dialog(
      alignment: const Alignment(0, -0.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 420),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
          },
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                    hintText: context.l.paletteHint, prefixIcon: const Icon(Icons.search)),
                onChanged: (v) => setState(() {
                  _query = v;
                  _active = 0;
                }),
                onSubmitted: (_) {
                  if (matches.isNotEmpty) {
                    Navigator.pop(context, matches[_active.clamp(0, matches.length - 1)].page.route);
                  }
                },
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                itemCount: matches.length,
                itemBuilder: (_, i) => ListTile(
                  dense: true,
                  selected: i == _active,
                  selectedTileColor: colors.sheet2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  leading: Icon(matches[i].page.icon, size: 18),
                  title: Text(matches[i].page.label),
                  trailing: Text(matches[i].workspace,
                      style: TextStyle(fontSize: 12, color: colors.ink3)),
                  onTap: () => Navigator.pop(context, matches[i].page.route),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
