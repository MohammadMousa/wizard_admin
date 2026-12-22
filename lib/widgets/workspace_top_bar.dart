import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_ext.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../state/locale_state.dart';
import '../state/theme_state.dart';
import '../theme/brand.dart';
import 'company_logo.dart';
import '../theme/company_themes.dart';
import '../utils/role_labels.dart';
import 'about_dialog.dart';
import 'command_palette.dart';
import 'error_dialog.dart';
import 'nav_model.dart';
import 'notification_bell.dart';

const double kTopBarHeight = 56;
const _chipFill = Color(0x14FFFFFF);

/// Wide screens: brand, organization, one tab per workspace, then search,
/// theme, language and the account menu. Always on the plum bar.
class WorkspaceTopBar extends StatelessWidget {
  final String currentRoute;
  const WorkspaceTopBar({super.key, required this.currentRoute});

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    final auth = context.watch<AuthState>();
    final nav = buildNav(auth, AppLocalizations.of(context));
    final active = workspaceFor(nav, currentRoute)?.id;
    final width = MediaQuery.sizeOf(context).width;
    final locale = context.watch<LocaleState>();
    return Material(
      color: colors.topbar,
      child: SizedBox(
        height: kTopBarHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            if (auth.isSuperAdmin) const _WizardBrand() else const _CompanyBrand(),
            // A page about the whole platform belongs to no company.
            if (auth.isSuperAdmin && width >= 1100 && currentRoute != Routes.platform) ...[
              const SizedBox(width: 16),
              ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: const OrganizationChip()),
            ],
            const SizedBox(width: 12),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                // The other layouts list the workspaces at the side.
                child: Row(children: [
                  if (auth.navLayout == 'top')
                    for (final w in nav) _Tab(workspace: w, selected: w.id == active),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            if (width >= 1600)
              _Chip(
                onTap: () => showCommandPalette(context),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.search, size: 15, color: colors.topbarInk.withValues(alpha: 0.75)),
                  const SizedBox(width: 8),
                  Text(context.l.searchOrJump,
                      style: TextStyle(fontSize: 13, color: colors.topbarInk.withValues(alpha: 0.75))),
                  const SizedBox(width: 20),
                  Text('Ctrl K',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(fontSize: 12, color: colors.topbarInk)),
                ]),
              )
            else
              IconButton(
                tooltip: '${context.l.searchOrJump} (Ctrl K)',
                icon: Icon(Icons.search, size: 20, color: colors.topbarInk),
                onPressed: () => showCommandPalette(context),
              ),
            NotificationBell(color: colors.topbarInk),
            const SizedBox(width: 6),
            // Nothing to switch when the company fixes light or dark.
            if (readThemeKey(auth.themeKey).mode == null) IconButton(
              tooltip: context.l.toggleTheme,
              icon: Icon(
                  Theme.of(context).brightness == Brightness.dark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  size: 19,
                  color: colors.topbarInk),
              onPressed: () => context.read<ThemeState>().toggle(Theme.of(context).brightness),
            ),
            const SizedBox(width: 4),
            _Chip(
              onTap: () => locale.toggle(),
              child: Text(locale.isArabic ? 'English' : 'العربية',
                  style: TextStyle(fontSize: 13, color: colors.topbarInk)),
            ),
            const SizedBox(width: 10),
            AccountMenu(currentRoute: currentRoute),
          ]),
        ),
      ),
    );
  }
}

/// The platform portal: the Wizard mark and name, labelled so it is never
/// taken for a company's dashboard.
class _WizardBrand extends StatelessWidget {
  const _WizardBrand();

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.auto_awesome, color: Brand.saffron, size: 20),
      const SizedBox(width: 8),
      const Text('Wizard',
          style: TextStyle(
              fontFamily: Brand.fontDisplay,
              fontWeight: FontWeight.w700,
              fontSize: 18,
              color: Colors.white)),
      const SizedBox(width: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
            color: Brand.saffron.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
        child: Text(context.l.brandPlatform.toUpperCase(),
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: colors.topbarInk)),
      ),
    ]);
  }
}

/// A company's dashboard: the company is the brand, Wizard a small credit.
class _CompanyBrand extends StatelessWidget {
  const _CompanyBrand();

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    final auth = context.watch<AuthState>();
    final name = auth.companyName ?? auth.appName;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      CompanyLogo(logoUrl: auth.companyLogoUrl, name: name, size: 36),
      const SizedBox(width: 10),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontFamily: Brand.fontDisplay,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    height: 1.15,
                    color: Colors.white)),
            Text(context.l.brandPoweredBy,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10, height: 1.2, color: colors.topbarInk.withValues(alpha: 0.7))),
          ],
        ),
      ),
    ]);
  }
}

class _Chip extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;
  const _Chip({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => Material(
        color: _chipFill,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), child: child),
        ),
      );
}

class _Tab extends StatelessWidget {
  final Workspace workspace;
  final bool selected;
  const _Tab({required this.workspace, required this.selected});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () {
          final first = workspace.pages.first.route;
          if (ModalRoute.of(context)?.settings.name != first) {
            Navigator.of(context).pushReplacementNamed(first);
          }
        },
        child: SizedBox(
          height: kTopBarHeight,
          child: IntrinsicWidth(
            child: Column(children: [
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(workspace.label,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: selected ? Colors.white : WizardColors.of(context).topbarInk.withValues(alpha: 0.72))),
                  ),
                ),
              ),
              Container(
                height: 3,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: selected ? Theme.of(context).colorScheme.secondary : Colors.transparent,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                ),
              ),
            ]),
          ),
        ),
      );
}

/// The company on screen. A super-admin with several can switch here.
class OrganizationChip extends StatelessWidget {
  const OrganizationChip({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final canPick = auth.isSuperAdmin && auth.organizations.isNotEmpty;
    final name = canPick
        ? (auth.actingOrganization?.name ?? context.l.pickOrganization)
        : (auth.companyName ?? auth.appName);
    if (name.isEmpty) return const SizedBox.shrink();
    final colors = WizardColors.of(context);
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: _chipFill, borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(radius: 4, backgroundColor: Theme.of(context).colorScheme.secondary),
        const SizedBox(width: 8),
        Flexible(
          child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: colors.topbarInk)),
        ),
        if (canPick && auth.organizations.length > 1)
          Icon(Icons.arrow_drop_down, size: 18, color: colors.topbarInk),
      ]),
    );
    if (!canPick || auth.organizations.length < 2) return chip;
    return PopupMenuButton<int>(
      tooltip: context.l.pickOrganization,
      onSelected: (id) {
        if (id == auth.actingOrganization?.id) return;
        final nav = Navigator.of(context);
        final route = ModalRoute.of(context)?.settings.name;
        context
            .read<AuthState>()
            .selectOrganization(auth.organizations.firstWhere((o) => o.id == id));
        // Reload the current screen for the new organization.
        nav.pushReplacementNamed(
            route == null || route == Routes.organizations ? Routes.dashboard : route);
      },
      itemBuilder: (_) => [
        for (final o in auth.organizations)
          CheckedPopupMenuItem<int>(
              value: o.id, checked: o.id == auth.actingOrganization?.id, child: Text(o.name)),
      ],
      child: chip,
    );
  }
}

/// Phone drawer header: the organization, theme and the account menu.
class ShellUserBar extends StatelessWidget {
  const ShellUserBar({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = WizardColors.of(context);
    return Material(
      color: colors.topbar,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          const Expanded(
              child: Align(alignment: AlignmentDirectional.centerStart, child: OrganizationChip())),
          IconButton(
            tooltip: context.l.toggleTheme,
            icon: Icon(Icons.contrast, size: 19, color: colors.topbarInk),
            onPressed: () => context.read<ThemeState>().toggle(Theme.of(context).brightness),
          ),
          AccountMenu(currentRoute: ModalRoute.of(context)?.settings.name ?? ''),
        ]),
      ),
    );
  }
}

/// Round avatar opening profile, about, refresh permissions, language and sign out.
class AccountMenu extends StatefulWidget {
  final String currentRoute;
  const AccountMenu({super.key, required this.currentRoute});

  @override
  State<AccountMenu> createState() => _AccountMenuState();
}

class _AccountMenuState extends State<AccountMenu> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAvatar());
  }

  /// Own picture (api level 5), fetched once per sign-in.
  Future<void> _loadAvatar() async {
    if (!mounted) return;
    final auth = context.read<AuthState>();
    final token = auth.token;
    if (token == null || auth.apiLevel < 5 || auth.avatarLoaded) return;
    try {
      final p = await ApiClient().getProfile(token);
      if (mounted) auth.setAvatar((p['avatarResourceId'] as num?)?.toInt());
    } catch (_) {
      // The initial letter stays; nothing else depends on it.
    }
  }

  /// Reloads role and permissions from the server; a gone session signs out.
  Future<void> _refreshSession() async {
    final auth = context.read<AuthState>();
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await auth.refreshSession();
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(context.l.sessionRefreshed)));
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        auth.logout();
        nav.pushReplacementNamed(Routes.login);
      } else if (mounted) {
        showErrorDialog(context, e.message);
      }
    } catch (e) {
      if (mounted) showErrorDialog(context, 'Could not refresh the session: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final auth = context.watch<AuthState>();
    final username = auth.username ?? '';
    final initial = username.isEmpty ? '' : username.characters.first.toUpperCase();
    final avatarId = auth.avatarResourceId;
    PopupMenuItem<String> item(String value, IconData icon, String label, [Color? color]) =>
        PopupMenuItem(
            value: value,
            child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon, size: 20, color: color),
                title: Text(label, style: color == null ? null : TextStyle(color: color))));
    return PopupMenuButton<String>(
      tooltip: '$username · ${roleDisplayName(auth.roleName, context.l)}',
      position: PopupMenuPosition.under,
      onSelected: (v) {
        switch (v) {
          case 'profile':
            if (widget.currentRoute != Routes.profile) {
              Navigator.of(context).pushNamed(Routes.profile);
            }
          case 'about':
            showAboutInfoDialog(context);
          case 'refresh':
            _refreshSession();
          case 'language':
            context.read<LocaleState>().toggle();
          case 'signout':
            context.read<AuthState>().logout();
            Navigator.of(context).pushReplacementNamed(Routes.login);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(
            enabled: false,
            child: Text('$username · ${roleDisplayName(auth.roleName, context.l)}',
                style: TextStyle(fontSize: 12, color: scheme.outline))),
        item('profile', Icons.person_outline, l.menuProfile),
        item('about', Icons.info_outline, l.menuAbout),
        item('refresh', Icons.sync, l.menuRefreshPermissions),
        item('language', Icons.translate,
            context.read<LocaleState>().isArabic ? l.languageEnglish : l.languageArabic),
        const PopupMenuDivider(),
        item('signout', Icons.logout_outlined, l.menuSignOut, scheme.error),
      ],
      child: CircleAvatar(
        radius: 16,
        backgroundColor: scheme.secondary,
        foregroundImage: avatarId == null ? null : NetworkImage(ApiClient().resourceUrl(avatarId)),
        onForegroundImageError: avatarId == null ? null : (_, _) {},
        child: initial.isEmpty
            ? Icon(Icons.person_outline, size: 18, color: scheme.onSecondary)
            : Text(initial,
                style: TextStyle(color: scheme.onSecondary, fontWeight: FontWeight.w700)),
      ),
    );
  }
}
