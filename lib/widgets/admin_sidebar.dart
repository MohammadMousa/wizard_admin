import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/app_localizations.dart';
import '../router/routes.dart';
import '../state/auth_state.dart';
import 'nav_model.dart';
import '../theme/brand.dart';
import 'adaptive_shell.dart' show kNarrowWidth;
import 'workspace_top_bar.dart' show ShellUserBar;

// Every screen mounts its own AdminSidebar and each named route owns its own
// PageStorageBucket, so the scroll position is kept in this app-wide offset.
double _navScrollOffset = 0;

/// Width of the side column on wide screens.
const double kSideWidth = 208;

/// Radius of the sheet's leading top corner, painted by the side column.
const double _sheetRadius = 28;

/// The quiet column beside the sheet: only the pages of the current workspace.
/// Workspaces themselves are tabs in the top bar. In the phone drawer it lists
/// every workspace, since there is no top bar there.
class AdminSidebar extends StatefulWidget {
  final String currentRoute;

  /// True when shown inside the phone slide-out panel (full width).
  final bool inDrawer;
  const AdminSidebar({super.key, required this.currentRoute, this.inDrawer = false});

  @override
  State<AdminSidebar> createState() => _AdminSidebarState();
}

/// Screens that make sense without a picked organization.
const _orgFreeRoutes = {
  Routes.platform,
  Routes.organizations,
  Routes.systemConfig,
  Routes.systemAudit,
  Routes.subscriptions,
  Routes.subscriptionCompany,
  Routes.profile,
};

class _AdminSidebarState extends State<AdminSidebar> {
  late final ScrollController _navController;

  @override
  void initState() {
    super.initState();
    _navController = ScrollController(initialScrollOffset: _navScrollOffset);
    _navController.addListener(() => _navScrollOffset = _navController.offset);
  }

  @override
  void dispose() {
    _navController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = WizardColors.of(context);
    final auth = context.watch<AuthState>();
    // A super-admin with several organizations and none picked would only see
    // empty data on org-scoped screens: send them to pick one first.
    if (auth.needsOrganizationPick && !_orgFreeRoutes.contains(widget.currentRoute)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && context.read<AuthState>().needsOrganizationPick) {
          Navigator.of(context).pushReplacementNamed(Routes.organizations);
        }
      });
    }

    // On phones the screens do not get a pinned column; the shell shows this
    // same content in a slide-out panel instead.
    if (!widget.inDrawer && MediaQuery.sizeOf(context).width < kNarrowWidth) {
      return const SizedBox.shrink();
    }

    final nav = buildNav(auth, l);
    final current = menuRouteFor(nav, widget.currentRoute);
    final shown = widget.inDrawer || auth.navLayout == 'sidebar'
        ? nav
        : [workspaceFor(nav, widget.currentRoute) ?? (nav.isEmpty ? null : nav.first)]
            .nonNulls
            .toList();

    final list = ListView(
      controller: _navController,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 16),
      children: [
        for (final w in shown) ...[
          _heading(context, w.label),
          for (var i = 0; i < w.sections.length; i++) ...[
            if (w.sections[i].title != null) _heading(context, w.sections[i].title!),
            if (w.sections[i].title == null && i > 0) const Divider(height: 24),
            for (final p in w.sections[i].pages) _NavLink(page: p, selected: p.route == current),
          ],
          const SizedBox(height: 8),
        ],
      ],
    );

    if (widget.inDrawer) {
      return Column(children: [
        const ShellUserBar(),
        Expanded(child: list),
      ]);
    }

    // The ground, ending in a notch that rounds the sheet's leading corner.
    return SizedBox(
      width: kSideWidth + _sheetRadius,
      child: Stack(children: [
        PositionedDirectional(
          top: 0, bottom: 0, start: 0, width: kSideWidth,
          child: ColoredBox(color: colors.ground, child: Material(type: MaterialType.transparency, child: list)),
        ),
        PositionedDirectional(
          top: 0, start: kSideWidth, width: _sheetRadius, height: _sheetRadius,
          child: CustomPaint(
              painter: _CornerPainter(colors.ground, Directionality.of(context) == TextDirection.rtl)),
        ),
        // The smaller bottom corner is the same shape upside down.
        PositionedDirectional(
          bottom: 0, start: kSideWidth, width: 12, height: 12,
          child: Transform.flip(
            flipY: true,
            child: CustomPaint(
                painter:
                    _CornerPainter(colors.ground, Directionality.of(context) == TextDirection.rtl)),
          ),
        ),
      ]),
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(10, 14, 10, 6),
        // One step above the page links, so a title is not taken for a link.
        child: Text(text,
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.w700, color: WizardColors.of(context).ink)),
      );
}

/// Fills the area outside a quarter circle with the ground color.
class _CornerPainter extends CustomPainter {
  final Color color;
  final bool rtl;
  const _CornerPainter(this.color, this.rtl);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width;
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(r, 0)
      ..arcToPoint(Offset(0, r), radius: Radius.circular(r), clockwise: false)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CornerPainter old) => old.color != color || old.rtl != rtl;
}

class _NavLink extends StatelessWidget {
  final NavPage page;
  final bool selected;
  const _NavLink({required this.page, required this.selected});

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? colors.navActive : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            // A tap on the current page's own entry from a sub-page goes back to it.
            if (ModalRoute.of(context)?.settings.name != page.route) {
              Navigator.of(context).pushReplacementNamed(page.route);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Text(page.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: selected ? colors.onNavActive : colors.ink2)),
          ),
        ),
      ),
    );
  }
}
