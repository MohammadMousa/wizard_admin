import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/auth_state.dart';
import '../theme/brand.dart';
import 'language_button.dart';
import 'admin_sidebar.dart';
import 'command_palette.dart';
import 'notification_bell.dart';
import 'subscription_banner.dart';
import 'workspace_rail.dart';
import 'workspace_top_bar.dart';

/// Below this width the admin uses its phone layout.
const double kNarrowWidth = 700;

/// Wraps a signed-in screen. On wide screens it puts the workspace bar above
/// the screen (which draws its own side column). On narrow screens the column is
/// hidden and shown in a slide-out panel opened from a top bar.
/// Ctrl/Cmd+K opens the page search on both.
class AdaptiveShell extends StatefulWidget {
  final String currentRoute;
  final Widget child;
  const AdaptiveShell({super.key, required this.currentRoute, required this.child});

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  String get currentRoute => widget.currentRoute;
  Widget get child => widget.child;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// App-wide, so it works wherever the keyboard focus is. Only the page on top
  /// answers; every route under it is mounted too.
  bool _onKey(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyK ||
        !(keys.isControlPressed || keys.isMetaPressed) ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    showCommandPalette(context);
    return true;
  }

  @override
  Widget build(BuildContext context) => _layout(context);

  Widget _layout(BuildContext context) {
    final colors = WizardColors.of(context);
    final rail = context.select<AuthState, bool>((a) => a.navLayout == 'rail');
    if (MediaQuery.sizeOf(context).width >= kNarrowWidth) {
      return Column(children: [
        WorkspaceTopBar(currentRoute: currentRoute),
        SubscriptionBanner(currentRoute: currentRoute),
        // The strip of ground above the sheet.
        Container(height: 14, color: colors.ground),
        // The ground also frames the sheet's far side and bottom.
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (rail) WorkspaceRail(currentRoute: currentRoute),
            Expanded(
              child: ColoredBox(
                color: colors.ground,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 14, bottom: 14),
                  child: ClipRRect(
                    borderRadius: const BorderRadiusDirectional.only(
                            topEnd: Radius.circular(12), bottomEnd: Radius.circular(12))
                        .resolve(Directionality.of(context)),
                    child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ]);
    }
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 48,
        titleSpacing: 0,
        backgroundColor: colors.topbar,
        foregroundColor: Colors.white,
        actions: [
          const LanguageButton(color: Colors.white),
          const NotificationBell(color: Colors.white),
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => showCommandPalette(context),
          ),
        ],
        leading: Builder(
          builder: (c) => IconButton(
            tooltip: 'Menu',
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(c).openDrawer(),
          ),
        ),
        title: Text(
            context.select<AuthState, String>((a) =>
                a.isSuperAdmin ? 'Wizard' : (a.companyName ?? a.appName)),
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
      drawer: Drawer(
        width: 290,
        elevation: 24,
        backgroundColor: colors.ground,
        shape: Border(
          right: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: SafeArea(
          child: AdminSidebar(currentRoute: currentRoute, inDrawer: true),
        ),
      ),
      body: Column(children: [
        SubscriptionBanner(currentRoute: currentRoute),
        Expanded(child: child),
      ]),
    );
  }
}

/// Outer side padding of a page: tighter on phones.
double pagePad(BuildContext context) =>
    MediaQuery.sizeOf(context).width < kNarrowWidth ? 12 : 24;

/// A row on wide screens; on phones the same children wrap onto several lines
/// (spacers and fixed gaps are dropped, the wrap supplies the spacing).
Widget adaptiveRow(BuildContext context, {required List<Widget> children}) {
  if (MediaQuery.sizeOf(context).width >= kNarrowWidth) return Row(children: children);
  return Wrap(
    alignment: WrapAlignment.start,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final w in children)
        if (w is! Spacer && !(w is SizedBox && w.child == null)) w,
    ],
  );
}
