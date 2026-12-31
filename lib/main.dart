import 'package:flutter/material.dart';
import 'l10n/l10n_ext.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'l10n/app_localizations.dart';
import 'state/locale_state.dart';
import 'theme/company_themes.dart';

import 'models/account_user.dart';
import 'models/category.dart';
import 'models/device.dart';
import 'models/employee.dart';
import 'models/role.dart';
import 'widgets/adaptive_shell.dart';
import 'widgets/signed_in_only.dart';
import 'models/store.dart';
import 'screens/roles_screen.dart';
import 'screens/role_edit_screen.dart';
import 'router/routes.dart';
import 'utils/browser_return.dart';
import 'screens/account_edit_screen.dart';
import 'screens/accounts_screen.dart';
import 'screens/advertisements_screen.dart';
import 'screens/device_edit_screen.dart';
import 'screens/device_logs_screen.dart';
import 'screens/device_status_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/employee_edit_screen.dart';
import 'screens/employees_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/categories_admin_screen.dart';
import 'screens/categories_screen.dart';
import 'screens/category_edit_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/accounting_categories_screen.dart';
import 'screens/customer_app_screen.dart';
import 'screens/purchase_summary_screen.dart';
import 'screens/stock_document_form_screen.dart';
import 'screens/stock_documents_screen.dart';
import 'screens/inventory_batches_screen.dart';
import 'screens/low_stock_screen.dart';
import 'screens/customer_statement_screen.dart';
import 'screens/customers_screen.dart';
import 'screens/receivables_screen.dart';
import 'screens/ledger_screen.dart';
import 'screens/profit_items_screen.dart';
import 'screens/profit_loss_screen.dart';
import 'screens/treasury_accounts_screen.dart';
import 'screens/landing_editor_screen.dart';
import 'screens/landing_pages_screen.dart';
import 'screens/login_screen.dart';
import 'screens/integration_logs_screen.dart';
import 'screens/inventory_operations_screen.dart';
import 'screens/inventory_stock_screen.dart';
import 'screens/inventory_visits_screen.dart';
import 'screens/inventory_wastes_screen.dart';
import 'screens/company_payments_screen.dart';
import 'screens/my_subscription_screen.dart';
import 'screens/zatca_screen.dart';
import 'screens/reviews_screen.dart';
import 'screens/digital_orders_screen.dart';
import 'screens/platform_screen.dart';
import 'screens/shipping_screen.dart';
import 'screens/odoo_admin_screen.dart';
import 'screens/subscription_company_screen.dart';
import 'screens/subscriptions_screen.dart';
import 'models/subscription.dart';
import 'screens/organization_properties_screen.dart';
import 'screens/profile_screen.dart';
import 'services/api_client.dart';
import 'screens/payment_methods_screen.dart';
import 'screens/payment_method_edit_screen.dart';
import 'models/payment_method.dart';
import 'screens/product_edit_screen.dart';
import 'screens/products_sales_screen.dart';
import 'screens/products_screen.dart';
import 'screens/receipt_info_edit_screen.dart';
import 'screens/register_screen.dart';
import 'screens/setup_screen.dart';
import 'state/deployment_state.dart';
import 'state/theme_state.dart';
import 'screens/resource_explorer_screen.dart';
import 'screens/charts_screen.dart';
import 'screens/store_edit_screen.dart';
import 'screens/offers_screen.dart';
import 'screens/coupons_screen.dart';
import 'screens/coupon_form_screen.dart';
import 'screens/coupon_report_screen.dart';
import 'screens/missing_products_screen.dart';
import 'screens/organizations_screen.dart';
import 'screens/stores_screen.dart';
import 'screens/warehouses_screen.dart';
import 'screens/inventory_movements_screen.dart';
import 'screens/invoices_screen.dart';
import 'screens/goods_receipt_form_screen.dart';
import 'screens/goods_receipts_screen.dart';
import 'screens/supplier_return_form_screen.dart';
import 'screens/supplier_returns_screen.dart';
import 'screens/customer_return_form_screen.dart';
import 'screens/customer_returns_screen.dart';
import 'screens/stocktake_detail_screen.dart';
import 'screens/stocktakes_screen.dart';
import 'screens/product_costs_screen.dart';
import 'screens/shifts_screen.dart';
import 'screens/payables_screen.dart';
import 'screens/supplier_payment_form_screen.dart';
import 'screens/supplier_payments_screen.dart';
import 'screens/supplier_statement_screen.dart';
import 'screens/suppliers_screen.dart';
import 'screens/purchase_orders_screen.dart';
import 'screens/purchase_order_form_screen.dart';
import 'screens/purchase_order_detail_screen.dart';
import 'screens/inventory_adjust_screen.dart';
import 'screens/stock_transfers_screen.dart';
import 'screens/stock_transfer_new_screen.dart';
import 'screens/stock_transfer_detail_screen.dart';
import 'screens/audit_screen.dart';
import 'screens/system_config_screen.dart';
import 'state/auth_state.dart';
import 'services/app_info.dart';
import 'config/app_config.dart';
import 'theme/brand.dart';
import 'utils/localized_name.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.init();
  await AppInfo.init();
  final localeState = LocaleState();
  await localeState.init();
  final themeState = ThemeState();
  await themeState.init();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthState()),
        ChangeNotifierProvider.value(value: DeploymentState.current),
        ChangeNotifierProvider.value(value: localeState),
        ChangeNotifierProvider.value(value: themeState),
      ],
      child: const WizardAdminApp(),
    ),
  );
}

class WizardAdminApp extends StatelessWidget {
  const WizardAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    final locale = context.watch<LocaleState>().locale;
    uiLanguage = locale.languageCode;
    final company = readThemeKey(context.select<AuthState, String?>((a) => a.themeKey));
    final arabic = context.watch<LocaleState>().isArabic;
    // A company's dashboard carries the company's name in the browser tab.
    final companyTitle = context.select<AuthState, String?>((a) => a.isSuperAdmin ? null : a.companyName);
    return MaterialApp(
      title: 'Wizard Admin',
      onGenerateTitle: (_) => companyTitle ?? 'Wizard Admin',
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: LocaleState.supported,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: _buildTheme(Brightness.light, arabic, company.theme),
      darkTheme: _buildTheme(Brightness.dark, arabic, company.theme),
      themeMode: company.mode ?? context.watch<ThemeState>().mode,
      onGenerateRoute: (settings) => _withShell(settings, _route(settings)),
      // On a reload the browser's address names a page. Building it here would
      // run it before the saved session is loaded, and it would sign the user
      // out. So the app always starts at the initializer, which routes onward.
      onGenerateInitialRoutes: (_) =>
          [MaterialPageRoute(builder: (_) => const _Initializer())],
    );
  }

  /// On narrow (phone) widths every signed-in screen gets a top bar with a menu
  /// button and a slide-out navigation panel; wide screens are left untouched.
  Route<dynamic>? _withShell(RouteSettings settings, Route<dynamic>? route) {
    // Signed-out pages have no workspace bar.
    const bare = {Routes.login, Routes.register, Routes.setup};
    if (route is! MaterialPageRoute || bare.contains(settings.name)) return route;
    return MaterialPageRoute(
      settings: settings,
      builder: (_) => SignedInOnly(
          builder: (c) =>
              AdaptiveShell(currentRoute: settings.name ?? '', child: route.builder(c))),
    );
  }

  Route<dynamic>? _route(RouteSettings settings) {
      switch (settings.name) {
        case Routes.login:
          return MaterialPageRoute(
              builder: (_) => const LoginScreen(), settings: settings);

        case Routes.platform:
          return MaterialPageRoute(
              builder: (context) => context.read<AuthState>().isSuperAdmin
                  ? const PlatformScreen()
                  : const DashboardScreen(),
              settings: settings);

        case Routes.dashboard:
          return MaterialPageRoute(
              builder: (_) => const DashboardScreen(), settings: settings);

        case Routes.organizationProperties:
          return MaterialPageRoute(
              builder: (_) => const OrganizationPropertiesScreen(), settings: settings);

        case Routes.deviceLogs:
          return MaterialPageRoute(
              builder: (_) => const DeviceLogsScreen(), settings: settings);

        case Routes.organizations:
          return MaterialPageRoute(
              builder: (_) => const OrganizationsScreen(), settings: settings);

        case Routes.systemConfig:
          return MaterialPageRoute(
              builder: (_) => const SystemConfigScreen(), settings: settings);

        case Routes.shipping:
          return MaterialPageRoute(
              builder: (_) => const ShippingScreen(), settings: settings);

        case Routes.reviews:
          return MaterialPageRoute(
              builder: (_) => const ReviewsScreen(), settings: settings);

        case Routes.digitalOrders:
          return MaterialPageRoute(
              builder: (_) => const DigitalOrdersScreen(), settings: settings);

        case Routes.zatca:
          return MaterialPageRoute(
              builder: (_) => const ZatcaScreen(), settings: settings);

        case Routes.mySubscription:
          return MaterialPageRoute(
              builder: (_) => const MySubscriptionScreen(), settings: settings);

        case Routes.subscriptions:
          return MaterialPageRoute(
              builder: (_) => const SubscriptionsScreen(), settings: settings);

        case Routes.subscriptionCompany:
          // A reload loses the chosen company: back to the list.
          final company = settings.arguments;
          return MaterialPageRoute(
              builder: (_) => company is SubscriptionSummary
                  ? SubscriptionCompanyScreen(company: company)
                  : const SubscriptionsScreen(),
              settings: settings);

        case Routes.systemAudit:
          return MaterialPageRoute(
              builder: (_) => const AuditScreen(), settings: settings);

        case Routes.deviceStatus:
          return MaterialPageRoute(
              builder: (_) => const DeviceStatusScreen(), settings: settings);

        case Routes.profile:
          return MaterialPageRoute(
              builder: (_) => const ProfileScreen(), settings: settings);

        case Routes.productsSales:
          return MaterialPageRoute(
              builder: (_) => const ProductsSalesScreen(), settings: settings);

        case Routes.stores:
          return MaterialPageRoute(
              builder: (_) => const StoresScreen(), settings: settings);

        case Routes.warehouses:
          return MaterialPageRoute(
              builder: (_) => const WarehousesScreen(), settings: settings);

        case Routes.storeEdit:
          final store = settings.arguments as Store?;
          return MaterialPageRoute(
              builder: (_) => StoreEditScreen(store: store), settings: settings);

        case Routes.accounts:
          return MaterialPageRoute(
              builder: (_) => const AccountsScreen(), settings: settings);

        case Routes.accountEdit:
          final account = settings.arguments as AccountUser?;
          return MaterialPageRoute(
              builder: (_) => AccountEditScreen(account: account), settings: settings);

        case Routes.employees:
          return MaterialPageRoute(
              builder: (_) => const EmployeesScreen(), settings: settings);

        case Routes.employeeEdit:
          final employee = settings.arguments as Employee?;
          return MaterialPageRoute(
              builder: (_) => EmployeeEditScreen(employee: employee), settings: settings);

        case Routes.roles:
          return MaterialPageRoute(
              builder: (_) => const RolesScreen(), settings: settings);

        case Routes.roleEdit:
          final role = settings.arguments as RoleInfo?;
          return MaterialPageRoute(
              builder: (_) => RoleEditScreen(role: role), settings: settings);

        case Routes.devices:
          return MaterialPageRoute(
              builder: (_) => const DevicesScreen(), settings: settings);

        case Routes.deviceEdit:
          final device = settings.arguments as Device?;
          return MaterialPageRoute(
              builder: (_) => DeviceEditScreen(device: device), settings: settings);

        case Routes.register:
          // A single-company install has no public signup.
          if (DeploymentState.current.isSingleTenant) {
            return MaterialPageRoute(
                builder: (_) => const LoginScreen(), settings: settings);
          }
          return MaterialPageRoute(
              builder: (_) => const RegisterScreen(), settings: settings);

        case Routes.setup:
          return MaterialPageRoute(
              builder: (_) => const SetupScreen(), settings: settings);

        case Routes.orders:
          return MaterialPageRoute(
              builder: (_) => const OrdersScreen(), settings: settings);

        case Routes.inventoryVisits:
          return MaterialPageRoute(
              builder: (_) => const InventoryVisitsScreen(), settings: settings);

        case Routes.inventoryTransfers:
          return MaterialPageRoute(
              builder: (context) => InventoryOperationsScreen(
                    title: context.l.navTransfers,
                    route: Routes.inventoryTransfers,
                    exportFilePrefix: 'inventory_transfers',
                    fetcher: ApiClient().getInventoryTransfers,
                  ),
              settings: settings);

        case Routes.inventoryReturns:
          return MaterialPageRoute(
              builder: (context) => InventoryOperationsScreen(
                    title: context.l.navReturns,
                    route: Routes.inventoryReturns,
                    exportFilePrefix: 'inventory_returns',
                    fetcher: ApiClient().getInventoryReturns,
                  ),
              settings: settings);

        case Routes.inventoryWastes:
          return MaterialPageRoute(
              builder: (_) => const InventoryWastesScreen(), settings: settings);

        case Routes.purchaseOrders:
          return MaterialPageRoute(
              builder: (_) => const PurchaseOrdersScreen(), settings: settings);

        case Routes.purchaseOrderForm:
          final editId = settings.arguments as int?;
          return MaterialPageRoute(
              builder: (_) => PurchaseOrderFormScreen(orderId: editId), settings: settings);

        case Routes.purchaseOrderView:
          final orderId = settings.arguments as int;
          return MaterialPageRoute(
              builder: (_) => PurchaseOrderDetailScreen(orderId: orderId), settings: settings);

        case Routes.goodsReceipts:
          return MaterialPageRoute(
              builder: (_) => const GoodsReceiptsScreen(), settings: settings);

        case Routes.goodsReceiptForm:
          final poId = settings.arguments as int?;
          return MaterialPageRoute(
              builder: (_) => GoodsReceiptFormScreen(purchaseOrderId: poId), settings: settings);

        case Routes.supplierReturns:
          return MaterialPageRoute(
              builder: (_) => const SupplierReturnsScreen(), settings: settings);

        case Routes.supplierReturnForm:
          final receiptId = settings.arguments as int?;
          return MaterialPageRoute(
              builder: (_) => SupplierReturnFormScreen(goodsReceiptId: receiptId), settings: settings);

        case Routes.stocktakes:
          return MaterialPageRoute(
              builder: (_) => const StocktakesScreen(), settings: settings);

        case Routes.stocktakeView:
          final stocktakeId = settings.arguments as int;
          return MaterialPageRoute(
              builder: (_) => StocktakeDetailScreen(stocktakeId: stocktakeId), settings: settings);

        case Routes.productCosts:
          return MaterialPageRoute(
              builder: (_) => const ProductCostsScreen(), settings: settings);

        case Routes.payables:
          return MaterialPageRoute(
              builder: (_) => const PayablesScreen(), settings: settings);

        case Routes.supplierPayments:
          return MaterialPageRoute(
              builder: (_) => const SupplierPaymentsScreen(), settings: settings);

        case Routes.supplierPaymentForm:
          final paySupplierId = settings.arguments as int?;
          return MaterialPageRoute(
              builder: (_) => SupplierPaymentFormScreen(supplierId: paySupplierId), settings: settings);

        case Routes.supplierStatement:
          final stmtSupplierId = settings.arguments as int;
          return MaterialPageRoute(
              builder: (_) => SupplierStatementScreen(supplierId: stmtSupplierId), settings: settings);

        case Routes.suppliers:
          return MaterialPageRoute(
              builder: (_) => const SuppliersScreen(), settings: settings);

        case Routes.customerReturns:
          return MaterialPageRoute(
              builder: (_) => const CustomerReturnsScreen(), settings: settings);

        case Routes.customerReturnForm:
          final returnOrderId = settings.arguments as String;
          return MaterialPageRoute(
              builder: (_) => CustomerReturnFormScreen(orderId: returnOrderId), settings: settings);

        case Routes.shifts:
          return MaterialPageRoute(
              builder: (_) => const ShiftsScreen(), settings: settings);

        case Routes.invoices:
          return MaterialPageRoute(
              builder: (_) => const InvoicesScreen(), settings: settings);

        case Routes.inventoryMovements:
          return MaterialPageRoute(
              builder: (_) => const InventoryMovementsScreen(), settings: settings);

        case Routes.stockTransfers:
          return MaterialPageRoute(
              builder: (_) => const StockTransfersScreen(), settings: settings);

        case Routes.stockTransferNew:
          return MaterialPageRoute(
              builder: (_) => const StockTransferNewScreen(), settings: settings);

        case Routes.stockTransferView:
          final transferId = settings.arguments as int;
          return MaterialPageRoute(
              builder: (_) => StockTransferDetailScreen(transferId: transferId), settings: settings);

        case Routes.inventoryAdjust:
          return MaterialPageRoute(
              builder: (_) => const InventoryAdjustScreen(), settings: settings);

        case Routes.inventoryStock:
          return MaterialPageRoute(
              builder: (_) => const InventoryStockScreen(), settings: settings);

        case Routes.advertisements:
          return MaterialPageRoute(
              builder: (_) => const AdvertisementsScreen(), settings: settings);

        case Routes.offers:
          return MaterialPageRoute(
              builder: (_) => const OffersScreen(), settings: settings);

        case Routes.coupons:
          return MaterialPageRoute(
              builder: (_) => const CouponsScreen(), settings: settings);

        case Routes.couponEdit:
          final cargs = (settings.arguments as Map<String, dynamic>?) ?? const {};
          return MaterialPageRoute<bool>(
              builder: (_) => CouponFormScreen(
                    couponId: cargs['couponId'] as int?,
                    startInBatch: cargs['batch'] == true,
                  ),
              settings: settings);

        case Routes.couponReport:
          return MaterialPageRoute(
              builder: (_) => const CouponReportScreen(), settings: settings);

        case Routes.missingProducts:
          return MaterialPageRoute(
              builder: (_) => const MissingProductsScreen(), settings: settings);

        case Routes.ledger:
          return MaterialPageRoute(builder: (_) => const LedgerScreen(), settings: settings);

        case Routes.profitLoss:
          return MaterialPageRoute(builder: (_) => const ProfitLossScreen(), settings: settings);

        case Routes.profitItems:
          return MaterialPageRoute(builder: (_) => const ProfitItemsScreen(), settings: settings);

        case Routes.treasuryAccounts:
          return MaterialPageRoute(builder: (_) => const TreasuryAccountsScreen(), settings: settings);

        case Routes.accountingCategories:
          return MaterialPageRoute(builder: (_) => const AccountingCategoriesScreen(), settings: settings);

        case Routes.customers:
          return MaterialPageRoute(builder: (_) => const CustomersScreen(), settings: settings);

        case Routes.customerStatement:
          final customerId = settings.arguments as int;
          return MaterialPageRoute(
              builder: (_) => CustomerStatementScreen(customerId: customerId), settings: settings);

        case Routes.receivables:
          return MaterialPageRoute(builder: (_) => const ReceivablesScreen(), settings: settings);

        case Routes.inventoryBatches:
          return MaterialPageRoute(builder: (_) => const InventoryBatchesScreen(), settings: settings);

        case Routes.lowStock:
          return MaterialPageRoute(builder: (_) => const LowStockScreen(), settings: settings);

        case Routes.stockDocuments:
          return MaterialPageRoute(builder: (_) => const StockDocumentsScreen(), settings: settings);

        case Routes.stockDocumentNew:
          return MaterialPageRoute(builder: (_) => const StockDocumentFormScreen(), settings: settings);

        case Routes.purchaseSummary:
          return MaterialPageRoute(builder: (_) => const PurchaseSummaryScreen(), settings: settings);

        case Routes.customerApp:
          return MaterialPageRoute(
              builder: (_) => const CustomerAppScreen(), settings: settings);

        case Routes.landingPages:
          return MaterialPageRoute(
              builder: (_) => const LandingPagesScreen(), settings: settings);

        case Routes.products:
          return MaterialPageRoute(
              builder: (_) => const ProductsScreen(), settings: settings);

        case Routes.categories:
          // With a Store argument → store-scoped view (from Stores screen)
          // Without argument → global picker view (from sidebar)
          return MaterialPageRoute(
              builder: (_) => settings.arguments is Store
                  ? CategoriesScreen(store: settings.arguments as Store)
                  : const CategoriesAdminScreen(),
              settings: settings);

        case Routes.categoryEdit:
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
              builder: (_) => CategoryEditScreen(
                category: args['category'] as Category,
                storeSlug: (args['store'] as Store?)?.name ?? args['storeSlug'] as String,
              ),
              settings: settings);

        case Routes.productEdit:
          final args = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
              builder: (_) => ProductEditScreen(
                productId: args['productId'] as int?,
                storeSlug: args['storeSlug'] as String,
                initialBarcode: args['initialBarcode'] as String?,
              ),
              settings: settings);

        case Routes.paymentMethods:
          return MaterialPageRoute(
              builder: (_) => PaymentMethodsScreen(
                  store: settings.arguments as Store),
              settings: settings);

        case Routes.receiptInfoEdit:
          return MaterialPageRoute(
              builder: (_) => ReceiptInfoEditScreen(
                  store: settings.arguments as Store?),
              settings: settings);

        case Routes.odooAdmin:
          return MaterialPageRoute(
              builder: (_) => const OdooAdminScreen(),
              settings: settings);

        case Routes.integrationLogs:
          return MaterialPageRoute(
              builder: (_) => const IntegrationLogsScreen(),
              settings: settings);

        case Routes.resourceExplorerGlobal:
          return MaterialPageRoute(
              builder: (_) => const ResourceExplorerScreen(),
              settings: settings);

        case Routes.resourceExplorer:
          return MaterialPageRoute(
              builder: (_) => ResourceExplorerScreen(
                  store: settings.arguments as Store),
              settings: settings);

        case Routes.landingEditor:
          final editorArgs = settings.arguments as Map<String, dynamic>;
          return MaterialPageRoute(
              builder: (_) => LandingEditorScreen(
                  store: editorArgs['store'] as Store?,
                  orgSlug: editorArgs['orgSlug'] as String,
                  pageKey: editorArgs['pageKey'] as String? ?? 'KIOSK_LANDING'),
              settings: settings);

        case Routes.charts:
          return MaterialPageRoute(
              builder: (_) => const ChartsScreen(), settings: settings);

        case Routes.paymentMethodEdit:
          return MaterialPageRoute(
              builder: (_) => PaymentMethodEditScreen(
                  method: settings.arguments as AdminPaymentMethodView),
              settings: settings);

        case Routes.companyPayments:
          return MaterialPageRoute(
              builder: (_) => const CompanyPaymentsScreen(),
              settings: settings);

        case Routes.paymentMethodsGlobal:
          return MaterialPageRoute(
              builder: (_) => const PaymentMethodsScreen(),
              settings: settings);

        case Routes.receiptInfoGlobal:
          return MaterialPageRoute(
              builder: (_) => const ReceiptInfoEditScreen(),
              settings: settings);

        default:
          return MaterialPageRoute(
              builder: (_) => const LoginScreen(), settings: settings);
      }
  }

  ThemeData _buildTheme(Brightness brightness, bool arabic, CompanyTheme? company) {
    final scheme = Brand.scheme(brightness, company);
    final colors = company?.colors(brightness) ??
        (brightness == Brightness.dark ? WizardColors.dark : WizardColors.light);
    // Arabic reads in IBM Plex Sans Arabic; it is also the fallback for Arabic
    // names shown inside the English interface.
    final ui = arabic ? Brand.fontArabic : Brand.fontUi;
    final display = arabic ? Brand.fontArabic : Brand.fontDisplay;
    const fallback = [Brand.fontArabic, Brand.fontUi, Brand.fontRiyal];
    OutlineInputBorder soft(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: c, width: w),
        );
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: [colors],
      scaffoldBackgroundColor: colors.sheet,
      cardTheme: CardThemeData(
        elevation: 0,
        color: colors.sheet,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.rule),
        ),
      ),
      dividerTheme: DividerThemeData(color: colors.rule, space: 1, thickness: 1),
      // One look for every text field and drop-down in the app.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.sheet,
        border: soft(colors.rule),
        enabledBorder: soft(colors.rule),
        focusedBorder: soft(scheme.primary, 1.5),
        errorBorder: soft(scheme.error),
        focusedErrorBorder: soft(scheme.error, 1.5),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: buttonShape)),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: buttonShape, side: BorderSide(color: colors.rule)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.sheet,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: const WidgetStatePropertyAll(Colors.transparent),
        headingTextStyle: TextStyle(
            fontFamily: ui, fontSize: 12, fontWeight: FontWeight.w500, color: colors.ink3),
        dataRowMinHeight: 40,
        dataRowMaxHeight: 52,
        dividerThickness: 0.6,
      ),
      fontFamily: ui,
      fontFamilyFallback: fallback,
    );
    TextStyle? head(TextStyle? t) => t?.copyWith(
        fontFamily: display, fontFamilyFallback: fallback, letterSpacing: arabic ? 0 : -0.5);
    final text = base.textTheme;
    return base.copyWith(
      textTheme: text.copyWith(
        displayLarge: head(text.displayLarge),
        displayMedium: head(text.displayMedium),
        displaySmall: head(text.displaySmall),
        headlineLarge: head(text.headlineLarge),
        headlineMedium: head(text.headlineMedium),
        headlineSmall: head(text.headlineSmall),
        titleLarge: head(text.titleLarge),
      ),
    );
  }
}

class _Initializer extends StatefulWidget {
  const _Initializer();

  @override
  State<_Initializer> createState() => _InitializerState();
}

class _InitializerState extends State<_Initializer> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final auth = context.read<AuthState>();
    await DeploymentState.current.load();
    await auth.init();
    if (!mounted) return;
    setState(() => _ready = true);
    if (!auth.isLoggedIn && DeploymentState.current.setupRequired) {
      Navigator.of(context).pushReplacementNamed(Routes.setup);
    } else if (auth.isLoggedIn && returnedInvoiceId != null && auth.canViewSubscription) {
      // Back from a payment page: the Subscription page checks the payment.
      Navigator.of(context).pushReplacementNamed(Routes.mySubscription);
    } else if (auth.isLoggedIn) {
      Navigator.of(context).pushReplacementNamed(
          auth.isSuperAdmin
              ? Routes.platform
              : auth.needsOrganizationPick ? Routes.organizations : Routes.dashboard);
    } else {
      Navigator.of(context).pushReplacementNamed(Routes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return const SizedBox.shrink();
  }
}
