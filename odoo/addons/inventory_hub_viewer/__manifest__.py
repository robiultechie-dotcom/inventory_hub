# -*- coding: utf-8 -*-
{
    "name": "InventoryHub Viewer",
    "version": "18.0.1.0.0",
    "category": "Inventory/Reporting",
    "summary": "Read-only ERP analytics viewer for external InventoryHub Rails registries",
    "description": """
InventoryHub Viewer (Read-Only ERP Connector)
=============================================
Connects Odoo 18 to external InventoryHub registries using inventory-scoped Bearer tokens.

Key Capabilities:
- Guided Import Wizard with live connection testing and idempotent upsert
- Normalized relational models for inventories, custom fields, and ranked top values
- Strict read-only viewer permissions with one-click live refresh and scheduled auto-sync
- Modern Kanban dashboard, smart KPI buttons, fill-rate progress bars, and Graph/Pivot analytics
    """,
    "author": "Md Robiul Islam",
    "license": "LGPL-3",
    "depends": ["base", "mail"],
    "external_dependencies": {"python": ["requests"]},
    "data": [
        "security/ir.model.access.csv",
        "data/ir_cron_data.xml",
        "views/import_wizard_views.xml",
        "views/inventory_field_views.xml",
        "views/inventory_views.xml",
        "views/menus.xml",
    ],
    "assets": {
        "web.assets_backend": [
            "inventory_hub_viewer/static/src/scss/inventory_hub.scss",
        ],
    },
    "application": True,
    "installable": True,
    "auto_install": False,
}