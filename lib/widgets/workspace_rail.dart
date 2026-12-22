import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../state/auth_state.dart';
import '../theme/brand.dart';
import 'nav_model.dart';

const double kRailWidth = 104;

/// The "rail" layout: the workspaces as a narrow strip of icons beside their
/// pages, in place of the top bar's tabs.
class WorkspaceRail extends StatelessWidget {
  final String currentRoute;
  const WorkspaceRail({super.key, required this.currentRoute});

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    final nav = buildNav(context.watch<AuthState>(), AppLocalizations.of(context));
    final active = workspaceFor(nav, currentRoute)?.id;
    return Material(
      color: colors.ground,
      child: SizedBox(
        width: kRailWidth,
        child: ListView(
          primary: false,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          children: [
            for (final w in nav)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Material(
                  color: w.id == active ? colors.navActive : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      final first = w.pages.first.route;
                      if (ModalRoute.of(context)?.settings.name != first) {
                        Navigator.of(context).pushReplacementNamed(first);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                      child: Column(children: [
                        Icon(w.icon,
                            size: 20,
                            color: w.id == active ? colors.onNavActive : colors.ink2),
                        const SizedBox(height: 3),
                        Text(w.label,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11,
                                color: w.id == active ? colors.onNavActive : colors.ink2)),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
