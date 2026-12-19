# Wizard Admin

Web dashboard for the Wizard retail platform, where a business runs its branches, warehouses, catalog, staff and POS terminals. Built with Flutter Web, in English and Arabic (right-to-left), with light and dark themes.

It is an independent app with its own name, theme, config and deployment.

[![Watch the Wizard demo video](https://img.youtube.com/vi/MHzkpqlXWlg/maxresdefault.jpg)](https://youtu.be/MHzkpqlXWlg)

*Watch the demo video.*

## Screenshots

The home page shows how today is going, daily revenue, terminal status and top products.

![Home page with today's sales, key figures, daily revenue, terminals and top products](docs/screenshots/01-dashboard.png)

Product sales by branch and category, with CSV and PDF export.

![Products sales report with totals and a table of items sold per branch](docs/screenshots/02-product-sales.png)

Revenue and order charts over a chosen period.

![Daily revenue and orders charts](docs/screenshots/03-charts.png)

The product catalog, with prices including VAT.

![Product grid with photos, prices and categories](docs/screenshots/04-products.png)

Platform administrators manage each company's plan and limits.

![Subscriptions list showing each company's plan, status, branches and devices](docs/screenshots/05-subscriptions.png)

*The screenshots use demo data. They were taken before the Customers and Accounting sections were added.*

## Features

| Area | What you can do |
| --- | --- |
| Home | Today's sales, items needing attention, terminal status |
| Reporting | Orders, invoices, cashier shifts, customer returns, coupon and product sales, charts |
| Inventory | Stock levels and movements, stock entry and documents, low stock, batches and expiry, transfers, costs, stocktakes, returns, visits, waste |
| Purchasing | Suppliers, purchase orders, goods receipts, supplier returns, payables and payments, purchase summary |
| Catalog | Products with units of measure, missing products, categories, import and export |
| Marketing | Advertisements, landing pages, customer app settings, offers, coupons |
| Customers | Customer list and statements, credit, receivables |
| Accounting | Ledger, profit and loss, profit per item, treasury accounts, expense and revenue categories |
| Administration | Branches, shipping, warehouses, accounts, cashiers, roles, payment methods, receipts, files, terminals, Odoo integration, companies, subscriptions, audit |

What each person sees depends on their role and permissions.

## Running it

Needs Flutter (Dart 3.12 or later) and the backend from `../wizard`, by default at http://localhost:8082.

```bash
flutter run -d chrome --web-port=4001   # the POS app uses 4002
flutter test
```

- The API base URL is read at runtime from `web/config.json`
- Brand colors live in `lib/theme/brand.dart`
- Translations live in `lib/l10n/`
