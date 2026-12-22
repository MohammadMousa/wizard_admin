import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../state/locale_state.dart';
import 'package:provider/provider.dart';

import '../router/routes.dart';
import '../services/api_client.dart';
import '../state/auth_state.dart';
import '../state/deployment_state.dart';
import '../theme/brand.dart';
import '../widgets/company_logo.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _companyCode = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;
  Timer? _lockTimer;
  Timer? _brandTimer;
  // The company named in the code field: its name and logo, once the server knows it.
  _CompanyBrandInfo? _brand;
  int _lockSeconds = 0;
  String _lockMessage = 'Account temporarily locked.';

  bool get _locked => _lockSeconds > 0;

  void _startLock(int seconds) {
    _lockTimer?.cancel();
    setState(() => _lockSeconds = seconds);
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() {
        _lockSeconds--;
        if (_lockSeconds <= 0) _error = null;
      });
      if (_lockSeconds <= 0) t.cancel();
    });
  }

  /// Shows the company's own name and logo once its code is typed.
  void _brandFor(String code) {
    _brandTimer?.cancel();
    final wanted = code.trim().toLowerCase();
    if (wanted.isEmpty) {
      if (_brand != null) setState(() => _brand = null);
      return;
    }
    _brandTimer = Timer(const Duration(milliseconds: 500), () async {
      _CompanyBrandInfo? found;
      try {
        final b = await ApiClient().getPublicBrand(wanted);
        final name = (b['name'] ?? b['nameEn'])?.toString();
        if (name != null && name.isNotEmpty) {
          found = _CompanyBrandInfo(name, b['nameAr']?.toString(), b['logoUrl']?.toString());
        }
      } catch (_) {} // an unknown code just keeps the Wizard look
      if (mounted && _companyCode.text.trim().toLowerCase() == wanted) {
        setState(() => _brand = found);
      }
    });
  }

  String get _countdown =>
      '${(_lockSeconds ~/ 60).toString().padLeft(2, '0')}:${(_lockSeconds % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _lockTimer?.cancel();
    _brandTimer?.cancel();
    _username.dispose();
    _password.dispose();
    _companyCode.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_locked) return;
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = AppLocalizations.of(context).loginRequired);
      return;
    }
    setState(() { _loading = true; _error = null; });
    final l = AppLocalizations.of(context);
    final multiCompany = !DeploymentState.current.isSingleTenant;
    final companyCode = multiCompany ? _companyCode.text.trim().toLowerCase() : '';
    try {
      final api = ApiClient();
      final data = await api.login(_username.text.trim(), _password.text, companyCode: companyCode);
      final token = data['token'] as String?;
      final username = data['username'] as String?;
      if (token == null) throw const ApiException(0, 'No token in response');
      if (mounted) {
        final auth = context.read<AuthState>();
        final nav = Navigator.of(context);
        await auth.setSession(
          token,
          username ?? _username.text.trim(),
          roleName: data['roleName'] as String?,
          permissions: (data['permissions'] as List?)?.cast<String>().toSet() ?? const {},
          appName: _appNameFrom((data['properties'] as Map?)?['appName']),
          companyName: data['companyName'] as String?,
          companyNameAr: data['companyNameAr'] as String?,
          logoUrl: data['logoUrl'] as String?,
        );
        nav.pushReplacementNamed(
            auth.isSuperAdmin
              ? Routes.platform
              : auth.needsOrganizationPick ? Routes.organizations : Routes.dashboard);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      final secs = e.retryAfterSeconds;
      setState(() {
        _loading = false;
        // With several companies a missing code is answered like a wrong password.
        final hint = multiCompany && companyCode.isEmpty && e.statusCode == 401;
        _error = (secs != null && secs > 0)
            ? null
            : (hint ? '${e.message}\n${l.loginCompanyCodeHint}' : e.message);
      });
      if (secs != null && secs > 0) {
        _lockMessage = e.message;
        _startLock(secs);
      }
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final form = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: _form(context, l, scheme, showBrand: !wide),
      ),
    );
    return Scaffold(
      backgroundColor: scheme.surfaceContainerLowest,
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 5, child: _BrandPanel(mark: _mark(44, nameColor: Colors.white), company: _brand != null)),
                Expanded(
                  flex: 4,
                  child: Center(child: SingleChildScrollView(child: form)),
                ),
              ],
            )
          : Center(child: SingleChildScrollView(child: form)),
    );
  }

  /// The company's mark when its code is known, otherwise Wizard's.
  Widget _mark(double size, {Color? nameColor}) {
    final b = _brand;
    if (b == null) return _BrandMark(size: size, nameColor: nameColor);
    final name = context.read<LocaleState>().isArabic ? (b.nameAr ?? b.name) : b.name;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      CompanyLogo(logoUrl: b.logoUrl, name: name, size: size),
      SizedBox(width: size * 0.3),
      Flexible(
        child: Text(name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontFamily: Brand.fontDisplay,
                fontWeight: FontWeight.w700,
                fontSize: size * 0.5,
                color: nameColor ?? Theme.of(context).colorScheme.primary)),
      ),
    ]);
  }

  Widget _form(BuildContext context, AppLocalizations l, ColorScheme scheme,
      {required bool showBrand}) {
    final text = Theme.of(context).textTheme;
    final company = context.watch<DeploymentState>().companyName;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showBrand) ...[
          Center(child: _mark(56)),
          const SizedBox(height: 12),
          Text(l.loginTagline,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 28),
        ],
        Text(l.loginWelcome, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(company ?? l.loginSubtitle, style: TextStyle(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 28),
        TextField(
          controller: _username,
          enabled: !_locked,
          autofocus: true,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: l.loginUsername,
            prefixIcon: const Icon(Icons.person_outline),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _password,
          enabled: !_locked,
          obscureText: _obscure,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _login(),
          decoration: InputDecoration(
            labelText: l.loginPassword,
            prefixIcon: const Icon(Icons.key_outlined),
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        if (!context.watch<DeploymentState>().isSingleTenant) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _companyCode,
            enabled: !_locked,
            autocorrect: false,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.done,
            onChanged: _brandFor,
            onSubmitted: (_) => _login(),
            decoration: InputDecoration(
              labelText: l.loginCompanyCode,
              prefixIcon: const Icon(Icons.apartment_outlined),
            ),
          ),
        ],
        if (_locked || _error != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _locked ? '$_lockMessage ${l.loginTryAgainIn(_countdown)}' : _error!,
              style: TextStyle(color: scheme.onErrorContainer, fontWeight: FontWeight.w600),
            ),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: (_loading || _locked) ? null : _login,
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          child: _loading
              ? const SizedBox(
                  width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(l.loginSignIn, style: const TextStyle(fontSize: 16)),
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: () => context.read<LocaleState>().toggle(),
          icon: const Icon(Icons.translate, size: 18),
          label: Text(context.watch<LocaleState>().isArabic ? l.languageEnglish : l.languageArabic),
        ),
      ],
    );
  }
}

/// The Wizard mark: a saffron spark on a plum tile, then the name.
class _BrandMark extends StatelessWidget {
  final double size;
  final Color? nameColor;
  const _BrandMark({required this.size, this.nameColor});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: const Color(0xFF3B1F5E),
              borderRadius: BorderRadius.circular(size * 0.28),
              border: Border.all(color: Brand.saffron.withValues(alpha: 0.6), width: 1.5),
            ),
            child: Icon(Icons.auto_awesome, color: Brand.saffron, size: size * 0.55),
          ),
          SizedBox(width: size * 0.3),
          Text('Wizard',
              style: TextStyle(
                  fontFamily: Brand.fontDisplay,
                  fontWeight: FontWeight.w700,
                  fontSize: size * 0.62,
                  letterSpacing: -0.5,
                  color: nameColor ?? Theme.of(context).colorScheme.primary)),
        ],
      );
}

/// Left side of the wide sign-in page: the brand on a plum gradient with a
/// short tagline and what the dashboard is for.
class _BrandPanel extends StatelessWidget {
  final Widget mark;
  final bool company;
  const _BrandPanel({required this.mark, required this.company});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    const onPlum = Color(0xFFF1EBFA);
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, color: Brand.saffron, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
                child: Text(text,
                    style: TextStyle(color: onPlum.withValues(alpha: 0.9), fontSize: 15))),
          ]),
        );
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [Color(0xFF3B1F5E), Color(0xFF241238)],
        ),
      ),
      child: Stack(
        children: [
          // Soft saffron glow and rings, for depth without an image.
          PositionedDirectional(
            end: -120,
            top: -120,
            child: Container(
              width: 380,
              height: 380,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  Brand.saffron.withValues(alpha: 0.28),
                  Brand.saffron.withValues(alpha: 0),
                ]),
              ),
            ),
          ),
          PositionedDirectional(
            start: -90,
            bottom: -90,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.06), width: 40),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 56, vertical: 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                mark,
                const Spacer(),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Text(l.loginTagline,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          height: 1.25,
                          fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 32),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(children: [
                    point(Icons.insights_outlined, l.loginPoint1),
                    point(Icons.point_of_sale_outlined, l.loginPoint2),
                    point(Icons.inventory_2_outlined, l.loginPoint3),
                  ]),
                ),
                const Spacer(),
                Text(company ? l.brandPoweredBy : l.appTitle,
                    style: TextStyle(color: onPlum.withValues(alpha: 0.5), fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompanyBrandInfo {
  final String name;
  final String? nameAr, logoUrl;
  const _CompanyBrandInfo(this.name, this.nameAr, this.logoUrl);
}

/// appName is stored as {"en":"Wizard","ar":"..."}; use the English name.
String? _appNameFrom(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString();
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) return (decoded['en'] ?? decoded.values.firstOrNull)?.toString();
  } catch (_) {}
  return text;
}
