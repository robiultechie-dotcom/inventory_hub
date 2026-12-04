# -*- coding: utf-8 -*-
from odoo import _, fields, models
from odoo.exceptions import UserError

from ..services.api_client import InventoryHubApiClient, InventoryHubApiError


class InventoryHubImportWizard(models.TransientModel):
    _name = "inventoryhub.import.wizard"
    _description = "Import Inventory from InventoryHub API"

    endpoint_url = fields.Char(
        string="API Endpoint URL",
        required=True,
        default="https://inventory-hub-pj8h.onrender.com/api/v1/inventory_summary",
        help="Full URL of your InventoryHub aggregated summary API endpoint.",
    )
    api_token = fields.Char(
        string="Inventory Bearer Token",
        required=True,
        help="Paste the invhub_... read-only token from your InventoryHub 'API & Odoo' tab.",
    )

    def action_test_connection(self):
        """Verify token & endpoint before importing, with instant toast feedback."""
        self.ensure_one()
        try:
            payload, latency_ms = InventoryHubApiClient.fetch_inventory_summary(
                self.endpoint_url,
                self.api_token,
            )
        except InventoryHubApiError as exc:
            raise UserError(str(exc)) from exc

        inv = payload.get("inventory") or {}
        summary = payload.get("summary") or {}
        return {
            "type": "ir.actions.client",
            "tag": "display_notification",
            "params": {
                "title": _("Connection Verified (HTTP 200 OK)"),
                "message": _(
                    "Connected to '%(title)s' — %(items)s items, %(fields)s custom fields (%(ms)s ms).",
                    title=inv.get("title") or "Inventory",
                    items=summary.get("total_items", 0),
                    fields=summary.get("fields_count", 0),
                    ms=latency_ms,
                ),
                "type": "success",
                "sticky": False,
            },
        }

    def action_import_inventory(self):
        """Fetch aggregated analytics from InventoryHub and open the synced viewer record."""
        self.ensure_one()
        try:
            payload, latency_ms = InventoryHubApiClient.fetch_inventory_summary(
                self.endpoint_url,
                self.api_token,
            )
        except InventoryHubApiError as exc:
            raise UserError(str(exc)) from exc

        record = self.env["inventoryhub.inventory"].upsert_from_payload(
            endpoint_url=self.endpoint_url,
            api_token=self.api_token,
            payload=payload,
            latency_ms=latency_ms,
        )

        return {
            "name": record.name,
            "type": "ir.actions.act_window",
            "res_model": "inventoryhub.inventory",
            "res_id": record.id,
            "view_mode": "form",
            "target": "current",
        }