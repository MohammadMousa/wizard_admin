class Routes {
  static const login           = '/login';
  static const dashboard       = '/dashboard';
  static const platform        = '/platform';
  static const profile         = '/profile';
  static const productsSales   = '/reports/products-sales';
  static const orders          = '/reports/orders';
  static const couponReport    = '/reports/coupons';

  // Administration
  static const stores          = '/stores';
  static const storeEdit       = '/stores/edit';
  static const warehouses      = '/warehouses';
  static const accounts        = '/accounts';
  static const accountEdit     = '/accounts/edit';
  static const organizationProperties = '/organization/properties';
  static const employees       = '/employees';
  static const employeeEdit    = '/employees/edit';
  static const roles           = '/roles';
  static const roleEdit        = '/roles/edit';
  static const devices         = '/devices';
  static const deviceEdit      = '/devices/edit';
  static const deviceLogs      = '/devices/logs';
  static const deviceStatus    = '/devices/status';
  static const register        = '/register';
  static const setup           = '/setup';

  // System (super-admin)
  static const systemConfig    = '/system/config';
  static const systemAudit     = '/system/audit';
  static const mySubscription      = '/subscription';
  static const shipping            = '/shipping';
  static const zatca               = '/zatca';
  static const reviews             = '/reviews';
  static const digitalOrders       = '/digital-orders';
  static const subscriptions       = '/system/subscriptions';
  static const subscriptionCompany = '/system/subscriptions/company';
  static const organizations   = '/organizations';

  // Catalog
  static const products        = '/products';
  static const missingProducts = '/products/missing';

  // Marketing
  static const advertisements  = '/advertisements';
  static const landingPages    = '/landing-pages';
  static const customerApp     = '/customer-app';
  static const stockDocuments  = '/inventory/documents';
  static const stockDocumentNew = '/inventory/documents/new';
  static const purchaseSummary = '/purchasing/summary';
  static const inventoryBatches = '/inventory/batches';
  static const lowStock        = '/inventory/low-stock';
  static const customers       = '/customers';
  static const customerStatement = '/customers/statement';
  static const receivables     = '/customers/receivables';
  static const ledger          = '/accounting/ledger';
  static const profitLoss      = '/accounting/profit-loss';
  static const profitItems     = '/accounting/profit-items';
  static const treasuryAccounts = '/accounting/treasury-accounts';
  static const accountingCategories = '/accounting/categories';
  static const offers          = '/offers';
  static const coupons         = '/coupons';
  static const couponEdit      = '/coupons/edit';

  // Reporting
  static const charts          = '/reports/charts';

  // Inventory
  static const inventoryVisits    = '/reports/inventory-visits';
  static const inventoryTransfers = '/reports/inventory-transfers';
  static const inventoryReturns   = '/reports/inventory-returns';
  static const inventoryStock     = '/reports/inventory-stock';
  static const purchaseOrders = '/purchasing/orders';
  static const purchaseOrderForm = '/purchasing/orders/form';
  static const purchaseOrderView = '/purchasing/orders/view';
  static const suppliers = '/purchasing/suppliers';
  static const goodsReceipts = '/purchasing/receipts';
  static const goodsReceiptForm = '/purchasing/receipts/new';
  static const payables = '/purchasing/payables';
  static const supplierPayments = '/purchasing/payments';
  static const supplierPaymentForm = '/purchasing/payments/new';
  static const supplierStatement = '/purchasing/statement';
  static const supplierReturns = '/purchasing/returns';
  static const supplierReturnForm = '/purchasing/returns/new';
  static const invoices = '/reports/invoices';
  static const customerReturns = '/reports/returns';
  static const shifts = '/reports/shifts';
  static const customerReturnForm = '/reports/returns/new';
  static const inventoryMovements = '/reports/inventory-movements';
  static const inventoryAdjust    = '/inventory/adjustments';
  static const stockTransfers     = '/inventory/stock-transfers';
  static const stocktakes         = '/inventory/stocktakes';
  static const productCosts       = '/inventory/costs';
  static const stocktakeView      = '/inventory/stocktakes/view';
  static const stockTransferNew   = '/inventory/stock-transfers/new';
  static const stockTransferView  = '/inventory/stock-transfers/view';
  static const inventoryWastes    = '/reports/inventory-wastes';

  // Global admin
  static const paymentMethodsGlobal    = '/payment-methods/global';
  static const paymentMethodEdit       = '/payment-methods/edit';
  static const companyPayments         = '/payment-methods/company';
  static const receiptInfoGlobal       = '/receipt-info/global';
  static const resourceExplorerGlobal  = '/resources/global';

  // Store-scoped (pushed with Store as argument)
  static const categories      = '/store/categories';
  static const categoryEdit    = '/category/edit';
  static const productEdit     = '/product/edit';
  static const paymentMethods  = '/payment-methods';
  static const receiptInfoEdit = '/receipt-info/edit';
  static const odooAdmin          = '/integrations/odoo';
  static const integrationLogs    = '/integrations/logs';
  static const resourceExplorer = '/resources';
  static const landingEditor   = '/landing-editor';
}
