import 'package:flutter/foundation.dart';
import '../services/api_client.dart';

/// What kind of install this is, from GET /api/public/deployment. When the call
/// fails the app behaves as a normal multi-tenant install (nothing hidden).
class DeploymentState extends ChangeNotifier {
  /// Readable from route builders that have no BuildContext.
  static DeploymentState current = DeploymentState();

  bool _singleTenant = false;
  bool _setupRequired = false;
  String? _companyName;

  bool get isSingleTenant => _singleTenant;

  /// Single-tenant and no company exists yet: show first-run setup.
  bool get setupRequired => _singleTenant && _setupRequired;
  String? get companyName => _singleTenant ? _companyName : null;

  Future<void> load() async {
    try {
      final d = await ApiClient().getDeployment();
      _singleTenant = d['deploymentMode'] == 'single_tenant';
      _setupRequired = d['setupRequired'] == true;
      final n = d['companyName']?.toString();
      _companyName = (n == null || n.isEmpty) ? null : n;
    } catch (_) {
      _singleTenant = false;
      _setupRequired = false;
      _companyName = null;
    }
    notifyListeners();
  }
}
