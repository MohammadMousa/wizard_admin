import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../router/routes.dart';
import '../state/auth_state.dart';
import '../state/deployment_state.dart';

/// The one definition of the navigation: the top bar, the side column, the
/// phone drawer and the Ctrl+K search all read it, so permissions live here.
class NavPage {
  final String route;
  final String label;
  final IconData icon;
  const NavPage(this.route, this.label, this.icon);
}

/// A run of pages in the side column, optionally under a small heading.
class NavSection {
  final String? title;
  final List<NavPage> pages;
  const NavSection(this.pages, {this.title});
}

class Workspace {
  final String id;
  final String label;
  final IconData icon;
  final List<NavSection> sections;
  const Workspace(this.id, this.label, this.icon, this.sections);

  List<NavPage> get pages => [for (final s in sections) ...s.pages];
}

/// Workspaces the signed-in user can see; empty sections and workspaces are left out.
List<Workspace> buildNav(AuthState auth, AppLocalizations l) {
  bool can(String p) => auth.hasPermission(p);
  final purchasing = can('VIEW_PURCHASING') || can('MANAGE_SUPPLIERS') || can('VIEW_PAYABLES') || can('MANAGE_PAYABLES');
  final payables = can('VIEW_PAYABLES') || can('MANAGE_PAYABLES');
  final stockWork = auth.canViewInventoryReports || can('MANAGE_INVENTORY');

  final all = <Workspace>[
    Workspace('home', l.navHome, Icons.home_outlined, [
      NavSection([
        if (auth.isSuperAdmin) NavPage(Routes.platform, l.navPlatform, Icons.hub_outlined),
        if (auth.canViewReports) NavPage(Routes.dashboard, l.navDashboard, Icons.dashboard_outlined),
        if (can('MANAGE_DEVICES'))
          NavPage(Routes.deviceStatus, l.navTerminalStatus, Icons.wifi_tethering_outlined),
      ]),
    ]),
    Workspace('reporting', l.navReporting, Icons.bar_chart_outlined, [
      NavSection([
        if (can('VIEW_ALL_ORDERS')) NavPage(Routes.orders, l.navOrders, Icons.receipt_long_outlined),
        if (can('VIEW_ALL_ORDERS') || auth.canViewReports)
          NavPage(Routes.invoices, l.navInvoices, Icons.description_outlined),
        if (can('VIEW_SHIFTS') || can('MANAGE_SHIFTS') || can('CASH_DRAWER'))
          NavPage(Routes.shifts, l.navShifts, Icons.point_of_sale_outlined),
        if (can('VIEW_ALL_ORDERS') || can('CREATE_RETURNS') || auth.canViewReports)
          NavPage(Routes.customerReturns, l.navCustomerReturns, Icons.assignment_return_outlined),
        if (auth.apiLevel >= 3 && can('VIEW_COUPONS'))
          NavPage(Routes.couponReport, l.navCouponSales, Icons.confirmation_number_outlined),
        if (auth.canViewReports) ...[
          NavPage(Routes.productsSales, l.navProductsSales, Icons.shopping_bag_outlined),
          NavPage(Routes.charts, l.navCharts, Icons.insert_chart_outlined),
        ],
      ]),
    ]),
    Workspace('inventory', l.navInventory, Icons.warehouse_outlined, [
      NavSection([
        if (auth.canViewInventoryReports) ...[
          NavPage(Routes.inventoryStock, l.navStock, Icons.inventory_2_outlined),
          NavPage(Routes.inventoryMovements, l.navMovements, Icons.history_toggle_off_outlined),
        ],
        if (can('MANAGE_INVENTORY'))
          NavPage(Routes.inventoryAdjust, l.navStockEntry, Icons.playlist_add_outlined),
        if (stockWork || can('VIEW_INVENTORY')) ...[
          NavPage(Routes.stockDocuments, l.navStockDocuments, Icons.description_outlined),
          NavPage(Routes.lowStock, l.navLowStock, Icons.notification_important_outlined),
          NavPage(Routes.inventoryBatches, l.navBatches, Icons.event_busy_outlined),
        ],
        if (stockWork) NavPage(Routes.stockTransfers, l.navStockTransfers, Icons.swap_horiz_outlined),
        if (can('VIEW_COSTS')) NavPage(Routes.productCosts, l.navCosts, Icons.price_change_outlined),
        if (stockWork) NavPage(Routes.stocktakes, l.navStocktakes, Icons.fact_check_outlined),
        if (auth.canViewInventoryReports) ...[
          NavPage(Routes.inventoryTransfers, l.navTransfers, Icons.north_east_outlined),
          NavPage(Routes.inventoryReturns, l.navReturns, Icons.south_west_outlined),
          NavPage(Routes.inventoryVisits, l.navVisits, Icons.badge_outlined),
        ],
        if (auth.canViewWastes) NavPage(Routes.inventoryWastes, l.navWastes, Icons.delete_sweep_outlined),
      ]),
    ]),
    Workspace('purchasing', l.navPurchasing, Icons.shopping_cart_checkout_outlined, [
      if (purchasing)
        NavSection([
          NavPage(Routes.purchaseOrders, l.navPurchaseOrders, Icons.assignment_outlined),
          NavPage(Routes.goodsReceipts, l.navGoodsReceipts, Icons.move_to_inbox_outlined),
          NavPage(Routes.supplierReturns, l.navSupplierReturns, Icons.assignment_return_outlined),
          if (payables) ...[
            NavPage(Routes.payables, l.navPayables, Icons.account_balance_outlined),
            NavPage(Routes.supplierPayments, l.navSupplierPayments, Icons.payments_outlined),
          ],
          NavPage(Routes.suppliers, l.navSuppliers, Icons.local_shipping_outlined),
        ]),
      if (can('VIEW_PURCHASING') || can('MANAGE_PURCHASING') || auth.canViewReports)
        NavSection([NavPage(Routes.purchaseSummary, l.navPurchaseSummary, Icons.summarize_outlined)]),
    ]),
    Workspace('catalog', l.navCatalog, Icons.category_outlined, [
      NavSection([
        if (can('VIEW_PRODUCTS')) ...[
          NavPage(Routes.products, l.navProducts, Icons.grid_view_outlined),
          NavPage(Routes.missingProducts, l.navMissingProducts, Icons.search_off_outlined),
        ],
        NavPage(Routes.categories, l.navCategories, Icons.category_outlined),
        if (can('EDIT_PRODUCTS'))
          NavPage(Routes.reviews, l.navReviews, Icons.rate_review_outlined),
        if (can('VIEW_ALL_ORDERS'))
          NavPage(Routes.digitalOrders, l.navDigitalOrders, Icons.cloud_download_outlined),
      ]),
    ]),
    Workspace('marketing', l.navMarketing, Icons.campaign_outlined, [
      NavSection([
        if (can('EDIT_RESOURCES')) ...[
          NavPage(Routes.advertisements, l.navAdvertisements, Icons.burst_mode_outlined),
          NavPage(Routes.landingPages, l.navPages, Icons.web_outlined),
        ],
        if (can('EDIT_RESOURCES') || auth.canManageSettings)
          NavPage(Routes.customerApp, l.navCustomerApp, Icons.phone_iphone_outlined),
        // Offers exist from backend api level 2; older backends have no endpoint.
        if (auth.apiLevel >= 2 && can('VIEW_OFFERS'))
          NavPage(Routes.offers, l.navOffers, Icons.local_offer_outlined),
        if (auth.apiLevel >= 3 && can('VIEW_COUPONS'))
          NavPage(Routes.coupons, l.navCoupons, Icons.confirmation_number_outlined),
      ]),
    ]),
    Workspace('customers', l.navCustomers, Icons.groups_outlined, [
      NavSection([
        if (can('VIEW_CUSTOMERS') || can('MANAGE_CUSTOMERS') || can('SELL_ON_CREDIT'))
          NavPage(Routes.customers, l.navCustomerList, Icons.person_outline),
        if (can('VIEW_CUSTOMERS') || can('MANAGE_CUSTOMERS'))
          NavPage(Routes.receivables, l.navReceivables, Icons.request_quote_outlined),
      ]),
    ]),
    Workspace('accounting', l.navAccounting, Icons.account_balance_wallet_outlined, [
      NavSection([
        if (can('VIEW_ACCOUNTING')) ...[
          NavPage(Routes.ledger, l.navLedger, Icons.menu_book_outlined),
          NavPage(Routes.profitLoss, l.navProfitLoss, Icons.stacked_line_chart_outlined),
        ],
        if (can('VIEW_ACCOUNTING') && can('VIEW_COSTS'))
          NavPage(Routes.profitItems, l.navProfitItems, Icons.paid_outlined),
        if (can('VIEW_ACCOUNTING')) ...[
          NavPage(Routes.treasuryAccounts, l.navTreasuryAccounts, Icons.savings_outlined),
          NavPage(Routes.accountingCategories, l.navAccountingCategories, Icons.label_outline),
        ],
      ]),
    ]),
    Workspace('admin', l.navAdministration, Icons.admin_panel_settings_outlined, [
      NavSection([
        if (auth.canManageSettings)
          NavPage(Routes.organizationProperties, l.navOrganizationSettings, Icons.tune),
        if (auth.canViewSubscription)
          NavPage(Routes.mySubscription, l.navMySubscription, Icons.card_membership_outlined),
        if (auth.canManageSettings || auth.isSuperAdmin)
          NavPage(Routes.zatca, l.navZatca, Icons.receipt_long_outlined),
        if (can('MANAGE_STORES')) ...[
          NavPage(Routes.stores, l.navBranches, Icons.store_outlined),
          NavPage(Routes.shipping, l.navShipping, Icons.local_shipping_outlined),
        ],
        if (can('MANAGE_WAREHOUSES') || auth.canViewInventoryReports)
          NavPage(Routes.warehouses, l.navWarehouses, Icons.warehouse_outlined),
        if (can('MANAGE_USERS')) NavPage(Routes.accounts, l.navAccounts, Icons.people_outline),
        if (can('MANAGE_EMPLOYEES')) NavPage(Routes.employees, l.navCashiers, Icons.badge_outlined),
        if (can('MANAGE_ROLES')) NavPage(Routes.roles, l.navRoles, Icons.admin_panel_settings_outlined),
        if (auth.canManagePaymentMethods)
          NavPage(Routes.companyPayments, l.navPaymentMethods, Icons.payment_outlined),
        if (auth.isSuperAdmin)
          NavPage(Routes.paymentMethodsGlobal, l.navPaymentDefaults, Icons.tune_outlined),
        if (auth.canManageSettings)
          NavPage(Routes.receiptInfoGlobal, l.navReceiptInfo, Icons.receipt_outlined),
        if (can('EDIT_RESOURCES'))
          NavPage(Routes.resourceExplorerGlobal, l.navFilesManager, Icons.folder_outlined),
      ]),
      NavSection(title: l.navPosTerminals, [
        if (can('MANAGE_DEVICES')) ...[
          NavPage(Routes.devices, l.navTerminals, Icons.devices_outlined),
          NavPage(Routes.deviceLogs, l.navTerminalLogs, Icons.receipt_long_outlined),
        ],
      ]),
      NavSection(title: l.navIntegrations, [
        if (auth.canManageIntegrations) ...[
          NavPage(Routes.odooAdmin, l.navOdoo, Icons.hub_outlined),
          NavPage(Routes.integrationLogs, l.navSyncLogs, Icons.sync_outlined),
        ],
      ]),
      NavSection(title: l.navSystem, [
        if (auth.apiLevel >= 3 && can('MANAGE_SYSTEM')) ...[
          // Where companies are added, so a multi-company server always has it.
          if (auth.organizations.length > 1 || !DeploymentState.current.isSingleTenant)
            NavPage(Routes.organizations, l.navOrganizations, Icons.apartment_outlined),
          NavPage(Routes.subscriptions, l.navSubscriptions, Icons.card_membership_outlined),
          NavPage(Routes.systemConfig, l.navSystemConfiguration, Icons.settings_applications_outlined),
        ],
        if (auth.canViewAudit) NavPage(Routes.systemAudit, l.navAudit, Icons.history_outlined),
      ]),
    ]),
  ];

  return [
    for (final w in all)
      if (w.sections.any((s) => s.pages.isNotEmpty))
        Workspace(w.id, w.label, w.icon, [
          for (final s in w.sections)
            if (s.pages.isNotEmpty) s,
        ]),
  ];
}

/// Pages that are not in the menu but belong under one that is.
const _routeAliases = {
  Routes.supplierStatement: Routes.payables,
};

/// The menu page [route] belongs to: itself, or the page it was opened from
/// (edit and detail routes sit under their list's path). Longest match wins.
String menuRouteFor(List<Workspace> nav, String route) {
  final wanted = _routeAliases[route] ?? route;
  var best = '';
  for (final w in nav) {
    for (final p in w.pages) {
      if (p.route == wanted) return p.route;
      if (wanted.startsWith('${p.route}/') && p.route.length > best.length) best = p.route;
    }
  }
  return best.isEmpty ? wanted : best;
}

Workspace? workspaceFor(List<Workspace> nav, String route) {
  final page = menuRouteFor(nav, route);
  for (final w in nav) {
    if (w.pages.any((p) => p.route == page)) return w;
  }
  return null;
}
