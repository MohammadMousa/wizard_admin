import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/organization.dart';
import '../router/routes.dart';
import '../state/auth_state.dart';
import '../state/deployment_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/framed_card.dart';
import '../widgets/new_company_dialog.dart';

/// Landing screen for a super-admin with several organizations: pick one to
/// explore. The session then acts as that organization on every screen.
class OrganizationsScreen extends StatelessWidget {
  const OrganizationsScreen({super.key});

  void _explore(BuildContext context, Organization org) {
    context.read<AuthState>().selectOrganization(org);
    Navigator.of(context).pushReplacementNamed(Routes.dashboard);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final auth = context.watch<AuthState>();
    final orgs = auth.organizations;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.organizations),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                  child: adaptiveRow(context,
                    children: [
                      Text(context.l.navOrganizations,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (auth.isSuperAdmin &&
                          auth.apiLevel >= 3 &&
                          !context.watch<DeploymentState>().isSingleTenant) ...[
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(context.l.newCompany),
                          onPressed: () => showNewCompanyDialog(context),
                        ),
                        const SizedBox(width: 8),
                      ],
                      IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: context.l.refresh,
                        onPressed: () => context.read<AuthState>().refreshOrganizations(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: orgs.isEmpty
                      ? Center(child: Text(context.l.noOrganizations))
                      : CardGrid(
                          itemCount: orgs.length,
                          itemBuilder: (_, i) {
                            final o = orgs[i];
                            final current = auth.actingOrganization?.id == o.id;
                            return FramedCard(
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: scheme.primary.withValues(alpha: 0.15),
                                    child: Icon(Icons.apartment_outlined, color: scheme.primary),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(o.name,
                                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                                        Text(
                                            [if (o.slug != null) o.slug!, '#${o.id}'].join('  ·  '),
                                            style: TextStyle(fontSize: 12, color: scheme.outline)),
                                      ],
                                    ),
                                  ),
                                  current
                                      ? Chip(label: Text(context.l.current))
                                      : FilledButton(
                                          onPressed: () => _explore(context, o),
                                          child: Text(context.l.explore),
                                        ),
                                ],
                              ),
                            );
                          },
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
