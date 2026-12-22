import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../router/routes.dart';
import '../state/auth_state.dart';

/// Sends someone who is signed out to the sign-in page, for a page opened by
/// its address. Decided once, so signing out does not disturb a page on its way
/// out.
class SignedInOnly extends StatefulWidget {
  final WidgetBuilder builder;
  const SignedInOnly({super.key, required this.builder});

  @override
  State<SignedInOnly> createState() => _SignedInOnlyState();
}

class _SignedInOnlyState extends State<SignedInOnly> {
  late final bool _allowed = context.read<AuthState>().isLoggedIn;

  @override
  void initState() {
    super.initState();
    if (_allowed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil(Routes.login, (_) => false);
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      _allowed ? widget.builder(context) : const Scaffold();
}
