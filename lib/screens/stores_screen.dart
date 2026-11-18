import '../l10n/l10n_ext.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../models/store.dart';
import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/admin_sidebar.dart';
import '../widgets/framed_card.dart';

class StoresScreen extends StatefulWidget {
  const StoresScreen({super.key});

  @override
  State<StoresScreen> createState() => _StoresScreenState();
}

class _StoresScreenState extends State<StoresScreen> {
  List<Store>? _stores;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final token = context.read<AuthState>().token;
    if (token == null) { _redirectLogin(); return; }
    try {
      final stores = await ApiClient().getAdminStores(token);
      if (!mounted) return;
      setState(() { _stores = stores; _loading = false; });
    } on ApiException catch (e) {
      if (e.statusCode == 401) { _redirectLogin(); return; }
      if (mounted) setState(() { _error = e.message; _loading = false; });
    }
  }

  void _redirectLogin() {
    context.read<AuthState>().logout();
    Navigator.of(context).pushReplacementNamed(Routes.login);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminSidebar(currentRoute: Routes.stores),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, style: TextStyle(color: scheme.error)),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: _load, child: Text(context.l.retry)),
                      ]))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(pagePad(context), 24, pagePad(context), 8),
                            child: adaptiveRow(context,
                              children: [
                                Text(context.l.navBranches,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w700)),
                                const Spacer(),
                                FilledButton.icon(
                                  icon: const Icon(Icons.add, size: 18),
                                  label: Text(context.l.newBranch),
                                  onPressed: () => Navigator.of(context)
                                      .pushNamed(Routes.storeEdit, arguments: null)
                                      .then((r) { if (r == true && mounted) _load(); }),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: _load,
                              child: CardGrid(
                                itemCount: _stores?.length ?? 0,
                                itemBuilder: (_, i) {
                                  final s = _stores![i];
                                  return FramedCard(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            s.imageResourceId != null
                                                ? ClipOval(
                                                    child: Image.network(
                                                      '${AppConfig.apiBaseUrl}/api/resources/${s.imageResourceId}',
                                                      width: 40,
                                                      height: 40,
                                                      fit: BoxFit.cover,
                                                      errorBuilder: (_, __, ___) => _StoreAvatarIcon(scheme: scheme),
                                                    ),
                                                  )
                                                : _StoreAvatarIcon(scheme: scheme),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(s.label(),
                                                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                                                  Text(s.name,
                                                      style: TextStyle(fontSize: 12, color: scheme.outline)),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.edit_outlined),
                                              tooltip: context.l.editBranch,
                                              onPressed: () => Navigator.of(context)
                                                  .pushNamed(Routes.storeEdit, arguments: s)
                                                  .then((r) { if (r == true && mounted) _load(); }),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            _StoreActionBtn(
                                              label: context.l.navCategories,
                                              icon: Icons.category_outlined,
                                              onTap: () => Navigator.of(context)
                                                  .pushNamed(Routes.categories, arguments: s),
                                            ),
                                            _StoreActionBtn(
                                              label: context.l.payment,
                                              icon: Icons.payment_outlined,
                                              onTap: () => Navigator.of(context)
                                                  .pushNamed(Routes.paymentMethods, arguments: s),
                                            ),
                                            _StoreActionBtn(
                                              label: context.l.landing,
                                              icon: Icons.web_outlined,
                                              onTap: () => Navigator.of(context)
                                                  .pushNamed(Routes.landingEditor, arguments: s),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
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

class _StoreAvatarIcon extends StatelessWidget {
  final ColorScheme scheme;
  const _StoreAvatarIcon({required this.scheme});

  @override
  Widget build(BuildContext context) => CircleAvatar(
        backgroundColor: scheme.primaryContainer,
        child: Icon(Icons.storefront_outlined, color: scheme.onPrimaryContainer),
      );
}

class _StoreActionBtn extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _StoreActionBtn({required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: IconButton(
          icon: Icon(icon, size: 20),
          onPressed: onTap,
          visualDensity: VisualDensity.compact,
        ),
      );
}
