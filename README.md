# InventoryHub

[![Ruby](https://img.shields.io/badge/Ruby-4.0-CC342D?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Rails](https://img.shields.io/badge/Rails-8.1-D30001?logo=rubyonrails&logoColor=white)](https://rubyonrails.org/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-14%2B-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Odoo](https://img.shields.io/badge/Odoo-18.0-714B67?logo=odoo&logoColor=white)](https://www.odoo.com/)
[![CI](https://img.shields.io/badge/CI-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)](.github/workflows/ci.yml)

**InventoryHub** is an enterprise-ready, full-stack dynamic inventory management platform built with **Ruby on Rails 8.1** and **PostgreSQL**. It enables teams to design unlimited custom inventory schemas, generate validated composite Custom IDs, collaborate safely with optimistic locking and granular RBAC, and integrate seamlessly with **Salesforce CRM**, **Odoo 18 ERP**, and **Microsoft Power Automate**.

* **Live Application:** https://inventory-hub-pj8h.onrender.com
* **Source Repository:** https://github.com/robiultechie-dotcom/inventory_hub

---

## Table of Contents

- [System Architecture](#system-architecture)
- [Core Platform Features](#core-platform-features)
- [Enterprise Integrations](#enterprise-integrations)
  - [1. Salesforce CRM Integration](#1-salesforce-crm-integration)
  - [2. Odoo 18 ERP Viewer & REST API v1](#2-odoo-18-erp-viewer--rest-api-v1)
  - [3. Power Automate & Dropbox Support Ticket Workflow](#3-power-automate--dropbox-support-ticket-workflow)
- [Security & Reliability Engineering](#security--reliability-engineering)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Local Setup & Docker](#local-setup--docker)
- [Environment Variables](#environment-variables)
- [Testing, Linting & Security Audits](#testing-linting--security-audits)

---

## System Architecture

```text
                       ┌─────────────────────────────┐
                       │     Browser (Hotwire UI)    │
                       │  Bootstrap 5 · Stimulus JS  │
                       └───────┬───────────────┬─────┘
                               │               │ Direct Signed Upload (SHA-1)
                               ▼               ▼
                 ┌─────────────────────────┐  ┌──────────────────────────┐
                 │  InventoryHub (Rails 8) │  │     Cloudinary CDN       │
                 │   Render · Puma · PG    │  └──────────────────────────┘
                 └──┬──────────┬────────┬──┘
                    │          │        │
  OAuth 2.0 +       │          │        │ OAuth 2.0 Refresh Token
  Composite API     │          │        │ (/2/files/upload JSON)
                    ▼          │        ▼
          ┌─────────────────┐  │  ┌───────────────────────────────────────┐
          │ Salesforce CRM  │  │  │  Dropbox (/support_tickets/*.json)    │
          │ Account+Contact │  │  └──────────────────┬────────────────────┘
          └─────────────────┘  │                     │ Trigger + Parse JSON
                               │                     ▼
     Bearer Token (invhub_...) │  ┌───────────────────────────────────────┐
     GET /api/v1/              │  │       Microsoft Power Automate        │
     inventory_summary         │  │   HTML Admin Emails + Teams Push      │
                               ▼  └───────────────────────────────────────┘
                 ┌─────────────────────────┐
                 │   Odoo 18 ERP Viewer    │
                 │  inventory_hub_viewer   │
                 │  Read-Only Analytics    │
                 └─────────────────────────┘
```

---

## Core Platform Features

* **Authentication & Role-Based Access Control (RBAC)**
  * Dual OAuth 2.0 sign-in via **Google** and **GitHub** (`OmniAuth 2.0`) plus email/password registration with BCrypt hashing and Rails 8 signed email confirmation tokens (24-hour expiration, auto-invalidated on confirmation).
  * **Guest (Read-Only)** browsing, **Public / Restricted** write-access delegation with user autocomplete, and a dedicated **Admin Panel** (`/admin/users`) supporting bulk block/unblock, admin promotion/demotion (including self-demotion), and account deletion.
* **Unlimited Dynamic Custom Fields & Validation Tuning**
  * Six configurable field types per inventory: `Single-Line Text`, `Multi-Line Text`, `Numeric`, `Document/Image Link`, `True/False`, and `One From List`.
  * Drag-and-drop field reordering (`SortableJS`), table column visibility toggles, min/max string length, ReDoS-safe regex validation (`0.2s` timeout), numeric bounds, and selectable option lists.
* **Composite Custom ID Builder (`CustomIdGenerator`)**
  * Supports up to 10 ordered segments across 8 element types: `Fixed text` (including Unicode/emoji), `20-bit random`, `32-bit random`, `6-digit random`, `9-digit random`, `GUID`, `Date/time`, and auto-incrementing `Sequence`.
  * Enforces live format validation and per-inventory uniqueness at both application and database index levels.
* **Optimistic Locking & Auto-Save Workspace**
  * `lock_version` concurrency protection on `Inventory` and `Item` records prevents lost updates and surfaces HTTP `409 Conflict` recovery options (`Reload Latest` or `Overwrite & Retry`).
* **Native PostgreSQL Full-Text Search**
  * GIN-indexed `to_tsvector('simple', ...)` search across inventory titles, descriptions, tags, comments, custom field values, and hyphenated Custom IDs, paired with live grouped suggestions (`TomSelect`) and a weighted Tag Cloud.
* **Collaboration, Cloud Media & Reporting**
  * Direct-to-Cloudinary signed image uploads (`POST /uploads/signature`) so image bytes never pass through the Rails server.
  * Live-polled Markdown discussions (ETag `304 Not Modified` polling), per-item likes, SQL-aggregated inventory statistics, and UTF-8 BOM **CSV** / styled **Excel (`.xlsx`)** exports.
* **Internationalization & Theming**
  * **English (`EN`)** and **Spanish (`ES`)** localization alongside persistent **Light / Dark** theme switching.

---

## Enterprise Integrations

### 1. Salesforce CRM Integration

Enables profile owners and administrators to synchronize user details directly into Salesforce CRM as linked records.

* **Access Control:** Triggered exclusively from the user profile page (`/users/:id`) by the profile owner or an administrator (`Users::SalesforceSyncsController`).
* **OAuth 2.0 & Atomic Composite Sync:**
  * `Salesforce::AuthClient` obtains and caches OAuth 2.0 Client Credentials tokens (`45 min` TTL).
  * `Salesforce::CrmSyncService` executes a single atomic Salesforce Composite API request (`allOrNone: true`, API `v62.0`) creating an **Account** and a linked **Contact** (`AccountId: "@{NewAccount.id}"`), with automatic token refresh and retry on HTTP `401`.
* **Record Linking:** Persists `salesforce_account_id`, `salesforce_contact_id`, and `salesforce_synced_at` on the `User` record and renders a direct link to the live Salesforce record.

### 2. Odoo 18 ERP Viewer & REST API v1

Exposes inventory-scoped analytics over a secure read-only API consumed by a custom Odoo 18 application.

#### Rails Aggregated API
* **Endpoint:** `GET /api/v1/inventory_summary`
* **Authentication:** Per-inventory 256-bit Bearer token (`invhub_...`) passed via `Authorization: Bearer <token>` (or `X-API-Token` header), verified using `ActiveSupport::SecurityUtils.secure_compare`. Query-string tokens are explicitly rejected.
* **Token Lifecycle UI:** Managed from each inventory's **API & Odoo** tab (`Inventories::ApiTokensController`) with Generate, Mask/Reveal, Copy, Rotate, Revoke, cURL generator, and an embedded Live JSON Playground.
* **Security Headers:** Enforces `Cache-Control: no-store` and `X-Content-Type-Options: nosniff`.

```bash
curl -s \
  -H "Authorization: Bearer invhub_<YOUR_API_TOKEN>" \
  -H "Accept: application/json" \
  "[https://inventory-hub-pj8h.onrender.com/api/v1/inventory_summary](https://inventory-hub-pj8h.onrender.com/api/v1/inventory_summary)"
```

<details>
<summary>Sample JSON Response Payload</summary>

```json
{
  "api_version": "1.0",
  "generated_at": "2026-12-06T12:00:00Z",
  "inventory": {
    "id": 1,
    "title": "Company Owned Computers & Workstations",
    "category": "Equipment",
    "creator_name": "Alex Rivera",
    "is_public": true,
    "tags": ["hardware", "laptops", "office"]
  },
  "summary": {
    "total_items": 5,
    "total_likes": 4,
    "total_comments": 2,
    "fields_count": 5
  },
  "fields": [
    {
      "id": 3,
      "name": "RAM (GB)",
      "field_type": "int",
      "field_type_label": "Numeric",
      "metrics": {
        "populated_count": 5,
        "fill_rate_percent": 100.0,
        "sum": 384.0,
        "average": 76.8,
        "min": 32.0,
        "max": 128.0,
        "range": 96.0
      }
    }
  ]
}
```

</details>

#### Custom Odoo 18 Addon (`odoo/addons/inventory_hub_viewer`)
* **Normalized Models:** `inventoryhub.inventory`, `inventoryhub.field`, and `inventoryhub.top.value` with SQL uniqueness on `external_id` for idempotent re-syncs.
* **Guided Import Wizard:** `inventoryhub.import.wizard` provides one-click **Test Connection** (latency + item/field verification) and **Import & Sync Inventory**.
* **Strict Read-Only Viewer:** Enforced at both ORM ACL level (`security/ir.model.access.csv`) and XML view level (`create="0" edit="0"`).
* **Executive Views & Automation:** Modern Kanban cards, List, tabbed Form view (All Fields, Numeric, Categorical & Top Values, Text & Boolean, Connection & Audit), Graph/Pivot analytics, manual **Refresh Live Data**, and hourly scheduled `ir.cron` sync.
* **Cloud-Hardened Deployment:** Includes `odoo/Dockerfile` and `odoo/entrypoint-cloud.sh` (auto-configures PostgreSQL role, disables `list_db` by default, pins `dbfilter`, and drops privileges to the `odoo` user).

### 3. Power Automate & Dropbox Support Ticket Workflow

Provides a global incident-reporting pipeline accessible from every page in the application.

* **Global Trigger:** Every page footer includes a **Create support ticket** button opening a modal (`shared/_support_ticket_modal.html.erb`) backed by `support_ticket_controller.js`.
* **Context Capture & Sanitization:** Collects `summary` (max 2,000 chars) and `priority` (`High`, `Average`, `Low`), automatically attaches `reported_by`, `reported_by_email`, active `inventory` title (or `"N/A"`), sanitized HTTP/HTTPS page `link`, active unblocked `admin_emails`, and UTC `created_at`.
* **Dropbox API Upload (`DropboxTicketUploader`):** Authenticates via OAuth 2.0 refresh token (`api.dropboxapi.com/oauth2/token`) and uploads a formatted JSON file (`ticket-YYYYMMDD-HHMMSS-<hex>.json`) to `/support_tickets`.
* **Power Automate Cloud Flow:**
  1. Triggers automatically when a new JSON file is created in Dropbox.
  2. Reads file content and parses the JSON schema (`Parse JSON`).
  3. Sends formatted HTML email alerts to every administrator listed in `admin_emails`.
  4. Dispatches instant mobile push notifications to the administrator via Microsoft Teams.

---

## Security & Reliability Engineering

| Control | Implementation |
| :--- | :--- |
| **Token Security** | Timing-safe Bearer token verification (`ActiveSupport::SecurityUtils.secure_compare`); raw API tokens hidden in Odoo via `groups="base.group_system"` |
| **Concurrency Control** | Optimistic locking (`lock_version`) on `Inventory` and `Item` models with explicit `409 Conflict` handling |
| **XSS & Link Sanitization** | Redcarpet HTML filtering + Rails `sanitize` allowlist for Markdown; strict `http://` / `https://` URI validation on user links and support ticket `source_link` |
| **ReDoS Protection** | Custom field regex validators compiled with Ruby's native `timeout: 0.2` guard and `120`-char pattern cap |
| **Zero-Proxy Media Uploads** | Browser requests short-lived SHA-1 signature (`Cache-Control: no-store`) and uploads directly to Cloudinary CDN |
| **Log & Secret Hygiene** | Sensitive parameters filtered (`filter_parameter_logging.rb`); `.env` and `config/master.key` excluded from Git and Docker images |

---

## Tech Stack

| Layer | Technologies |
| :--- | :--- |
| **Backend** | Ruby 4.0, Ruby on Rails 8.1, Puma, Solid Cache / Queue / Cable |
| **Database** | PostgreSQL 14+ (GIN Full-Text Search Indexes, JSONB, Cascading FKs) |
| **Frontend** | ERB, Bootstrap 5.3, Hotwire (Turbo & Stimulus), Importmap, TomSelect, EasyMDE, SortableJS |
| **Authentication** | OmniAuth 2.0 (`omniauth-google-oauth2`, `omniauth-github`), BCrypt, Rails 8 Signed Tokens |
| **Integrations** | Salesforce Composite REST API (`v62.0`), Odoo 18 Addon (Python / XML / SCSS), Dropbox API v2, Microsoft Power Automate |
| **Exports & Media** | `csv` (UTF-8 BOM), `caxlsx` (`.xlsx`), Cloudinary Direct Uploads |
| **QA & CI/CD** | Minitest, Capybara + Selenium (Headless Chrome E2E), RuboCop, Brakeman, Importmap Audit, GitHub Actions, Render, Docker |

---

## Project Structure

```text
inventory_hub/
├── app/
│   ├── controllers/
│   │   ├── admin/                  # Bulk user management & RBAC
│   │   ├── api/v1/                 # Token-scoped read-only summary API
│   │   ├── inventories/            # API token generation, rotation & revocation
│   │   ├── users/                  # Salesforce CRM sync endpoint
│   │   └── support_tickets_controller.rb
│   ├── javascript/controllers/     # Stimulus controllers (workspace, search, tokens, sync, tickets)
│   ├── models/                     # Inventory, Item, CustomField, ItemFieldValue, User, etc.
│   ├── services/
│   │   ├── api/                    # InventoryAggregationService
│   │   ├── salesforce/             # AuthClient, CrmSyncService, custom errors
│   │   ├── custom_id_generator.rb
│   │   ├── dropbox_ticket_uploader.rb
│   │   └── inventory_exporter.rb
│   └── views/                      # Responsive Bootstrap 5 views & modals
├── config/                         # Routes, OmniAuth, locales (en/es), mailers
├── db/                             # Migrations, GIN FTS indexes, schema, idempotent seeds
├── odoo/
│   ├── addons/inventory_hub_viewer/# Custom Odoo 18 read-only analytics module
│   ├── Dockerfile                  # Cloud deployment image
│   ├── entrypoint-cloud.sh         # Hardened cloud entrypoint
│   └── docker-compose.yml          # Local Odoo 18 + PostgreSQL 16 stack
├── test/                           # Model, service, controller, integration & E2E system tests
├── .github/workflows/ci.yml        # Automated security, lint, unit & E2E CI pipeline
├── Dockerfile                      # Production multi-stage Rails container
└── render.yaml                     # Render Infrastructure-as-Code blueprint
```

---

## Local Setup & Docker

### Prerequisites
* **Ruby 4.0+** & Bundler
* **PostgreSQL 14+**
* **Docker & Docker Compose** *(optional, for running Odoo 18 locally)*

### 1. Run the Rails Application

```bash
git clone [https://github.com/robiultechie-dotcom/inventory_hub.git](https://github.com/robiultechie-dotcom/inventory_hub.git)
cd inventory_hub
bundle install
cp .env.example .env
```

Update `.env` with your local database and integration credentials, then initialize the database and start the server:

```bash
bin/rails db:prepare
bin/rails server
```

Open `http://localhost:3000`.

### 2. Run the Odoo 18 Viewer Locally (Optional)

```bash
cd odoo
docker compose up -d
```

1. Open `http://localhost:8069` and initialize your Odoo database.
2. Navigate to **Apps**, click **Update Apps List**, and install **InventoryHub Viewer**.
3. Open **InventoryHub → Import Inventory**, paste your API endpoint URL and `invhub_...` Bearer token from any inventory's **API & Odoo** tab, and click **Import & Sync Inventory**.

---

## Environment Variables

See `.env.example` for the ready-to-use template.

| Group | Variables | Purpose |
| :--- | :--- | :--- |
| **Core & DB** | `APP_HOST`, `ADMIN_EMAIL`, `DATABASE_URL` *(or `DB_USERNAME`, `DB_PASSWORD`, `DB_HOST`)* | Hostname, designated admin promotion, and PostgreSQL connection |
| **OAuth 2.0** | `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` | Social sign-in via Google and GitHub |
| **Email** | `MAILER_FROM`, `SMTP_ADDRESS`, `SMTP_PORT`, `SMTP_DOMAIN`, `SMTP_USERNAME`, `SMTP_PASSWORD` *(optional: `GOOGLE_MAILER_URL`, `GOOGLE_MAILER_SECRET`)* | Registration confirmation emails |
| **Cloudinary** | `CLOUDINARY_URL` *(signed)* or `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_UPLOAD_PRESET` *(unsigned)* | Direct-from-browser cloud image uploads |
| **Salesforce** | `SALESFORCE_INSTANCE_URL`, `SALESFORCE_CLIENT_ID`, `SALESFORCE_CLIENT_SECRET`, `SALESFORCE_API_VERSION` | OAuth 2.0 Client Credentials & Composite API CRM sync |
| **Dropbox** | `DROPBOX_APP_KEY`, `DROPBOX_APP_SECRET`, `DROPBOX_REFRESH_TOKEN` *(or `DROPBOX_ACCESS_TOKEN`)*, `DROPBOX_FOLDER_PATH` | Support ticket JSON upload for Power Automate |

---

## Testing, Linting & Security Audits

GitHub Actions (`.github/workflows/ci.yml`) automatically runs all five checks on every push and pull request:

```bash
# Prepare test database and run unit, service, controller & integration tests
bundle exec rails db:test:prepare
bundle exec rails test

# Run Headless Chrome browser E2E system tests
bundle exec rails test:system

# Code style (RuboCop Rails Omakase)
bundle exec rubocop

# Static security vulnerability analysis (Brakeman)
bundle exec brakeman --no-pager

# JavaScript importmap dependency audit
bin/importmap audit
```

---

## Author

**Md Robiul Islam** — Full-Stack Ruby on Rails Developer