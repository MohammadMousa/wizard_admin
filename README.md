# Wizard Admin

Web dashboard for the Wizard retail platform, where a business runs its branches, warehouses, catalog, staff and POS terminals. Built with Flutter Web, in English and Arabic (right-to-left), with light and dark modes and a theme and menu layout for each company.

It is an independent app with its own name, theme, config and deployment.

[![Watch the Wizard demo video](https://img.youtube.com/vi/CQsAerFCw7w/hqdefault.jpg)](https://youtu.be/CQsAerFCw7w)

*Watch the demo video.*

## Screenshots

The home page shows how today is going, daily revenue, terminal status and top products.

![Home page with today's sales, key figures, daily revenue, terminals and top products](docs/screenshots/01-dashboard.png)

Credit customers with limits, payment terms and what they owe.

![Customers list with credit limits, payment terms, amount owed and available credit](docs/screenshots/02-customers.png)

Profit and loss for a period, compared with the one before.

![Profit and loss with sales, returns, costs and net profit against the previous period](docs/screenshots/03-profit-and-loss.png)

A company's subscription: plan, terms, and invoices, with renewal for the same plan or a custom renewal.

![Company subscription page with plan terms, Renew and Custom renewal buttons and paid invoices](docs/screenshots/04-subscription.png)

Platform administrators manage each company's plan and limits.

![Subscriptions list showing each company's plan, status, branches and devices](docs/screenshots/05-subscriptions.png)

*The screenshots use sample data.*

## Features

| Area | What you can do |
| --- | --- |
| Home | Today's sales, items needing attention, terminal status; notifications for company owners and platform administrators |
| Reporting | Orders, invoices, cashier shifts, customer returns, coupon and product sales, charts |
| Inventory | Stock levels and movements, stock entry and documents, low stock, batches and expiry, transfers, costs, stocktakes, returns, visits, waste |
| Purchasing | Suppliers, purchase orders, goods receipts, supplier returns, payables and payments, purchase summary |
| Catalog | Products with units of measure, missing products, categories, import and export |
| Marketing | Advertisements, landing pages, customer app settings, offers, coupons |
| Customers | Customer list and statements, credit, receivables |
| Accounting | Ledger, profit and loss, profit per item, treasury accounts, expense and revenue categories |
| Administration | Branches, shipping, warehouses, accounts, cashiers, roles, payment methods, receipts, files, terminals, Odoo integration, companies, subscriptions, audit, the company's theme and menu layout |

What each person sees depends on their role and permissions.

## Subscriptions

For a platform that serves several companies.

**Platform administrators** have their own home page with monthly recurring revenue, subscription revenue over twelve months, companies by state, renewals due and recent activity. They set plans, prices and the platform currency; record payments; grant courtesy days, or approve and reject the requests for them; suspend and resume subscriptions; choose the ways to pay; approve or reject payment claims; export a subscriber report to Excel; and send messages to one company or all.

**Company owners** see their subscription and create its invoices. They pay online through the platform's Stripe or MyFatoorah account, or pay by hand (bank transfer, cash and others) and report it with a reference and an optional receipt. A short renewal (one or two weeks, or one to three months) is invoiced and paid the same way. Free extra time is asked for as courtesy days, with a reason, and the platform administrator decides; every request and grant is kept in a report that can be exported.

## Branding

A company's dashboard shows the company's name and logo as its brand, with a small "Powered by Wizard" credit. The logo is the one set in the company's receipt details. The sign-in page shows it once the company code is typed, and the browser tab carries the company name. Each company chooses one of six colour themes (optionally fixed to light or dark) and one of three menu layouts (sidebar, top bar or side rail). The platform administrators' portal keeps its own fixed Wizard look and is labelled Platform, so it cannot be mistaken for a company's dashboard.

The language can be switched between English and Arabic on every screen, including sign-in, without losing the page.

## Planned

- Screens for automatic card charging of renewals
- Email and Telegram notices: choosing what is sent and to whom
- E-invoicing settings
- A switch for listing a company on the marketplace
- Storefront and domain settings for Enterprise companies (these need new plan features on the server first)

## Running it

Needs Flutter (Dart 3.12 or later) and the backend from `../wizard`, by default at http://localhost:8082.

```bash
flutter run -d chrome --web-port=4001   # the POS app uses 4002
flutter test
```

- The API base URL is read at runtime from `web/config.json`
- Brand colors live in `lib/theme/brand.dart`, company themes in `lib/theme/company_themes.dart`
- Translations live in `lib/l10n/`
