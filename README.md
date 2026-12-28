# WEFTLINE buyer workspace preview

This is a local, browser-based product preview for the first WEFTLINE workflow. It is designed around the operating model described in the supplied seed-round material: start with knitwear, combine product development and landed-cost estimates with a curated production network, and support buyer-approved replenishment from store sales and stock.

## Open it

Open `index.html` in a current desktop or mobile browser. For install and offline-cache behavior, run `node preview-server.js` from this folder and open `http://127.0.0.1:8765`. No account or environment variables are needed for this preview.

## Included in this preview

- Buyer overview, sourcing pipeline, assortment, product studio, supplier network, orders, and replenishment screens.
- English, German, and Chinese UI switching.
- Search and review filters, sourcing request and reorder dialogs, product brief details, and responsive mobile navigation.
- Sample prices, supplier records, and retail signals. They are illustrative and are not connected to a live customer, factory, POS, or ERP.

## Next production steps

Persist users, products, quotes, and order milestones in a database; add buyer, supplier, and WEFTLINE operations roles; connect buyer POS/ERP data; replace indicative cost and replenishment examples with reviewed calculations; then deploy the PWA.

## Product references used

- [Fashion Linq / HVEG](https://hveggroup.com/divisions/fashion-linq/) — managed design, sourcing, production, quality, and delivery.
- [Fashion Cloud](https://www.fashion.cloud/brand-order) — digital wholesale workflows and buyer-reviewed reorder options.
- [知衣供应链](https://gyl.zhiyitech.cn/) — online design-to-production workflow and small-batch response claims.
- [辛巴达产业](https://singbada.cn/cn/about.html) — digital production management and flexible factory network.
- [McKinsey, The State of Fashion 2026](https://www.mckinsey.com/~/media/mckinsey/industries/retail/our%20insights/state%20of%20fashion/2026/the-state-of-fashion-2026.pdf) — digital RFQs, dynamic landed-cost visibility, and AI-assisted sourcing.
- [European Commission, Digital Product Passport for textile and apparel](https://single-market-economy.ec.europa.eu/single-market/digital-product-passport/textile-apparel_en) — product data and traceability considerations for a later compliance layer.
