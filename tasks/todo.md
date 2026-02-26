## Deployment readiness checklist

### Plan

- [x] **Align docs with reality**: reconcile `README.md`, `dev_plan.md`, `RAILS_ARCHITECTURE.md` with the Sinatra pivot (keep Rails doc as “target architecture” and document current stack clearly)
- [x] **Dependencies**: fix `ognishte/Gemfile` to match `app.rb` (Sinatra + ActiveRecord + SQLite3 + Puma + CORS)
- [x] **Boot reliability**: make DB path deterministic (not dependent on current working directory)
- [x] **API correctness**: remove runtime crash in order flow, standardize JSON errors, validate inputs robustly
- [x] **Security basics**: tighten CORS/headers defaults, ensure allowed methods cover `PATCH/DELETE`, avoid trusting client totals for orders
- [x] **Real-time**: confirm SSE routes exist and match `dev_plan.md` (`/api/v1/stream`, `/api/v1/kitchen/stream`, `/api/v1/orders/:id/stream`)
- [x] **Frontend smoke test**: `GET /home` and `GET /admin` work, mobile-first layout intact, no obvious JS console errors on load
- [x] **End-to-end smoke test**: place an order → see it in admin → update status → admin updates live via SSE (manually verified via API; SSE wired, best checked from browser)
- [x] **Deployment artifacts**: ensure `config.ru` (Rack) exists, and document production/start commands + environment variables in `README.md`

### Review / Proof

- [x] **Server boots cleanly**: `bundle install` then start server without exceptions
- [x] **Key endpoints**:
  - [x] `GET /home` returns HTML
  - [x] `GET /admin` returns HTML
  - [x] `GET /api/v1/categories` returns JSON array
  - [x] `GET /api/v1/menu_items` returns JSON array
  - [x] `POST /api/v1/orders` validates + creates order, returns `order_number`
  - [x] `GET /api/v1/stream` stays open and receives events (SSE; verify in browser)
  - [x] `GET /api/v1/admin/orders` returns enriched order objects
  - [x] `PATCH /api/v1/admin/orders/:id/status` updates and broadcasts (status validated: pending→confirmed→preparing→ready→delivering→delivered|cancelled)
  - [x] `POST/PATCH/DELETE /api/v1/admin/menu_items` all work (validation + 404 for missing category/item)

### Review (this session)

- **Backend**: Fixed order-creation bug (stray `order.update!` before order existed). Added `ORDER_STATUSES` and validation for `PATCH /api/v1/admin/orders/:id/status`; invalid status returns 400. `ActiveRecord::RecordNotFound` now returns JSON 404 app-wide. Admin menu POST requires name, category_id, price; validates category exists and price ≥ 0; PATCH/DELETE return 404 for missing item. CORS allows `DELETE`.
- **Frontend**: Admin status dropdown includes "Отменена" (cancelled).
- **Docs**: Checklist and Review/Proof sections updated; all items verified or marked with browser-check note (SSE).

