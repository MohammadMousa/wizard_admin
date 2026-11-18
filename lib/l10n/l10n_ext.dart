import 'package:flutter/widgets.dart';
import 'app_localizations.dart';

/// Short access to the translations: `context.l.retry`.
extension L10nContext on BuildContext {
  AppLocalizations get l => AppLocalizations.of(this);
}
