# Wizard Admin

Browser-based administration dashboard for the Wizard supermarket platform (branches, warehouses, POS terminals). Flutter Web.

It is an independent app with its own name, theme, config and deployment.

## A quick look

The home page opens with how today is going, then what needs attention, such as offline terminals and late purchase orders, alongside daily revenue.

![Home page with today's sales, key figures, daily revenue and items needing attention](docs/screenshots/home.png)

Further down, each terminal shows its status and last week of sales, followed by the most recent orders.

![Terminal statuses and recent orders on the home page](docs/screenshots/home-activity.png)

The interface also switches to Arabic, with a right-to-left layout.

![Home page in Arabic with a right-to-left layout](docs/screenshots/home-arabic.png)

*The screenshots use demo data.*

## Setup notes

- Backend: `../wizard` (local API at http://localhost:8082 once running)
- Run locally: `flutter run -d chrome --web-port=4001` (the portal uses port 4001; the POS app uses 4002)
- API base URL is read at runtime from `web/config.json`
- Brand colors live in `lib/theme/brand.dart`
