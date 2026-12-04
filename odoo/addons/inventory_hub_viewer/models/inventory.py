# -*- coding: utf-8 -*-
import html
import logging
import re
from datetime import datetime, timezone

from odoo import _, api, fields, models
from odoo.exceptions import UserError

from ..services.api_client import InventoryHubApiClient, InventoryHubApiError

_logger = logging.getLogger(__name__)


class InventoryHubInventory(models.Model):
    _name = "inventoryhub.inventory"
    _description = "InventoryHub External Registry"
    _inherit = ["mail.thread"]
    _order = "last_synced_at desc, id desc"

    name = fields.Char(string="Inventory Title", required=True, tracking=True)
    external_id = fields.Integer(string="External Inventory ID", required=True, index=True)
    description = fields.Text(string="Description")
    description_html = fields.Html(
        string="Formatted Description",
        compute="_compute_description_formatted",
        sanitize=True,
    )
    description_plain = fields.Text(
        string="Summary Description",
        compute="_compute_description_formatted",
    )
    category_name = fields.Char(string="Category", index=True)
    creator_name = fields.Char(string="Creator")
    is_public = fields.Boolean(string="Public Registry", default=False)
    tags_display = fields.Char(string="Tags")

    # Connection metadata (raw token restricted to System Administrators)
    api_version = fields.Char(string="API Version", default="1.0")
    endpoint_url = fields.Char(string="API Endpoint URL", required=True)
    api_token = fields.Char(
        string="Bearer Token",
        groups="base.group_system",
        copy=False,
    )
    masked_token = fields.Char(
        string="API Token",
        compute="_compute_masked_token",
    )

    # Aggregated KPI counters from Rails summary payload
    total_items = fields.Integer(string="Total Items", default=0)
    total_likes = fields.Integer(string="Total Likes", default=0)
    total_comments = fields.Integer(string="Comments", default=0)
    fields_count = fields.Integer(string="Custom Fields", default=0)

    # Derived executive KPIs
    avg_fill_rate = fields.Float(
        string="Avg. Data Completeness (%)",
        digits=(5, 2),
        compute="_compute_analytics_overview",
        store=True,
    )
    numeric_fields_count = fields.Integer(
        string="Numeric Fields Count",
        compute="_compute_analytics_overview",
        store=True,
    )
    categorical_fields_count = fields.Integer(
        string="Categorical Fields Count",
        compute="_compute_analytics_overview",
        store=True,
    )

    # Remote & local sync telemetry
    remote_generated_at = fields.Datetime(string="Payload Generated At", readonly=True)
    remote_created_at = fields.Datetime(string="Created in InventoryHub", readonly=True)
    remote_updated_at = fields.Datetime(string="Updated in InventoryHub", readonly=True)
    last_synced_at = fields.Datetime(string="Last Synced", readonly=True)
    last_latency_ms = fields.Integer(string="Last API Latency (ms)", readonly=True)
    sync_state = fields.Selection(
        [
            ("synced", "Live Synced"),
            ("error", "Sync Error"),
        ],
        string="Sync Status",
        default="synced",
        required=True,
        tracking=True,
    )
    last_error = fields.Text(string="Last Sync Error", readonly=True)

    # Normalized relational children
    field_ids = fields.One2many(
        "inventoryhub.field",
        "inventory_id",
        string="All Custom Fields",
    )
    numeric_field_ids = fields.One2many(
        "inventoryhub.field",
        "inventory_id",
        string="Numeric Fields",
        domain=[("field_type", "=", "int")],
    )
    categorical_field_ids = fields.One2many(
        "inventoryhub.field",
        "inventory_id",
        string="Categorical Fields",
        domain=[("field_type", "in", ["string", "select", "link"])],
    )
    text_field_ids = fields.One2many(
        "inventoryhub.field",
        "inventory_id",
        string="Text Fields",
        domain=[("field_type", "=", "text")],
    )
    boolean_field_ids = fields.One2many(
        "inventoryhub.field",
        "inventory_id",
        string="Boolean Fields",
        domain=[("field_type", "=", "bool")],
    )
    top_value_ids = fields.One2many(
        "inventoryhub.top.value",
        "inventory_id",
        string="Top Categorical Values",
    )

    _sql_constraints = [
        (
            "external_id_unique",
            "UNIQUE(external_id)",
            "This InventoryHub registry has already been imported.",
        ),
    ]

    @staticmethod
    def _format_inline_markdown(line):
        escaped = html.escape(line)
        escaped = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", escaped)
        escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
        escaped = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"<em>\1</em>", escaped)
        return escaped

    @classmethod
    def _markdown_to_html(cls, text):
        if not text:
            return False

        blocks = []
        list_items = []

        def flush_list():
            if list_items:
                blocks.append(f"<ul>{''.join(list_items)}</ul>")
                list_items.clear()

        for raw_line in text.splitlines():
            line = raw_line.strip()
            if not line:
                flush_list()
                continue
            if line.startswith(("- ", "* ")):
                item_html = cls._format_inline_markdown(line[2:].strip())
                list_items.append(f"<li>{item_html}</li>")
            else:
                flush_list()
                blocks.append(f"<p>{cls._format_inline_markdown(line)}</p>")

        flush_list()
        return "".join(blocks)

    @staticmethod
    def _markdown_to_plain(text):
        if not text:
            return ""
        cleaned_lines = []
        for raw_line in text.splitlines():
            line = raw_line.strip()
            if not line:
                continue
            line = re.sub(r"^[-*]\s+", "• ", line)
            line = re.sub(r"\*\*(.+?)\*\*", r"\1", line)
            line = re.sub(r"`([^`]+)`", r"\1", line)
            line = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"\1", line)
            cleaned_lines.append(line)
        return " ".join(cleaned_lines)

    @api.depends("description")
    def _compute_description_formatted(self):
        for rec in self:
            rec.description_html = self._markdown_to_html(rec.description)
            rec.description_plain = self._markdown_to_plain(rec.description)

    @api.depends("api_token")
    def _compute_masked_token(self):
        for rec in self:
            raw = (rec.sudo().api_token or "").strip()
            if len(raw) > 12:
                rec.masked_token = f"{raw[:7]}••••••••••••{raw[-4:]}"
            elif raw:
                rec.masked_token = "••••••••••••"
            else:
                rec.masked_token = _("Not configured")

    @api.depends("field_ids.fill_rate_percent", "field_ids.field_type")
    def _compute_analytics_overview(self):
        for rec in self:
            all_fields = rec.field_ids
            if all_fields:
                rec.avg_fill_rate = round(
                    sum(all_fields.mapped("fill_rate_percent")) / len(all_fields), 2
                )
            else:
                rec.avg_fill_rate = 0.0
            rec.numeric_fields_count = len(all_fields.filtered(lambda f: f.field_type == "int"))
            rec.categorical_fields_count = len(
                all_fields.filtered(lambda f: f.field_type in ("string", "select", "link"))
            )

    @staticmethod
    def _parse_iso_datetime(value):
        if not value or not isinstance(value, str):
            return False
        try:
            dt = datetime.fromisoformat(value.replace("Z", "+00:00"))
            if dt.tzinfo is not None:
                dt = dt.astimezone(timezone.utc).replace(tzinfo=None)
            return dt
        except ValueError:
            return False

    @api.model
    def upsert_from_payload(self, endpoint_url, api_token, payload, latency_ms=0):
        """Idempotently create or update an inventory and all its typed analytics."""
        inv_data = payload.get("inventory") or {}
        summary = payload.get("summary") or {}
        fields_data = payload.get("fields") or []

        external_id = int(inv_data["id"])
        tags = inv_data.get("tags") or []
        tags_str = ", ".join(f"#{t}" for t in tags) if isinstance(tags, list) else ""

        field_commands = [(5, 0, 0)]
        for idx, fdata in enumerate(fields_data, start=1):
            metrics = fdata.get("metrics") or {}
            top_commands = []
            for rank, tv in enumerate(metrics.get("top_values") or [], start=1):
                top_commands.append(
                    (
                        0,
                        0,
                        {
                            "rank": rank,
                            "value_label": str(tv.get("value") or ""),
                            "occurrence_count": int(tv.get("count") or 0),
                            "percentage": float(tv.get("percentage") or 0.0),
                        },
                    )
                )

            field_commands.append(
                (
                    0,
                    0,
                    {
                        "external_field_id": int(fdata.get("id") or 0),
                        "name": fdata.get("name") or _("Unnamed Field"),
                        "field_type": fdata.get("field_type") or "string",
                        "field_type_label": fdata.get("field_type_label") or fdata.get("field_type") or "",
                        "description": fdata.get("description") or "",
                        "position": int(fdata.get("position") or idx),
                        "show_in_table": bool(fdata.get("show_in_table")),
                        "populated_count": int(metrics.get("populated_count") or 0),
                        "fill_rate_percent": float(metrics.get("fill_rate_percent") or 0.0),
                        "has_numeric_data": metrics.get("average") is not None,
                        "numeric_sum": float(metrics["sum"]) if metrics.get("sum") is not None else 0.0,
                        "numeric_average": float(metrics["average"]) if metrics.get("average") is not None else 0.0,
                        "numeric_min": float(metrics["min"]) if metrics.get("min") is not None else 0.0,
                        "numeric_max": float(metrics["max"]) if metrics.get("max") is not None else 0.0,
                        "numeric_range": float(metrics["range"]) if metrics.get("range") is not None else 0.0,
                        "distinct_count": int(metrics.get("distinct_count") or 0),
                        "has_text_data": metrics.get("average_length") is not None,
                        "text_average_length": (
                            float(metrics["average_length"])
                            if metrics.get("average_length") is not None
                            else 0.0
                        ),
                        "boolean_true_count": int(metrics.get("true_count") or 0),
                        "boolean_false_count": int(metrics.get("false_count") or 0),
                        "boolean_true_percentage": float(metrics.get("true_percentage") or 0.0),
                        "top_value_ids": top_commands,
                    },
                )
            )

        vals = {
            "name": inv_data.get("title") or f"Inventory #{external_id}",
            "external_id": external_id,
            "description": inv_data.get("description") or "",
            "category_name": inv_data.get("category") or _("Uncategorized"),
            "creator_name": inv_data.get("creator_name") or _("Unknown"),
            "is_public": bool(inv_data.get("is_public")),
            "tags_display": tags_str,
            "api_version": str(payload.get("api_version") or "1.0"),
            "endpoint_url": endpoint_url.strip(),
            "api_token": api_token.strip(),
            "total_items": int(summary.get("total_items") or 0),
            "total_likes": int(summary.get("total_likes") or 0),
            "total_comments": int(summary.get("total_comments") or 0),
            "fields_count": int(summary.get("fields_count") or len(fields_data)),
            "remote_generated_at": self._parse_iso_datetime(payload.get("generated_at")),
            "remote_created_at": self._parse_iso_datetime(inv_data.get("created_at")),
            "remote_updated_at": self._parse_iso_datetime(inv_data.get("updated_at")),
            "last_synced_at": fields.Datetime.now(),
            "last_latency_ms": int(latency_ms or 0),
            "sync_state": "synced",
            "last_error": False,
            "field_ids": field_commands,
        }

        sudo_self = self.sudo()
        existing = sudo_self.search([("external_id", "=", external_id)], limit=1)
        if existing:
            existing.write(vals)
            action_verb = _("re-synced")
            record = existing
        else:
            record = sudo_self.create(vals)
            action_verb = _("imported")

        record.message_post(
            body=_(
                "Registry %(action)s from InventoryHub API v%(ver)s "
                "(%(items)s items, %(fields)s fields, %(ms)s ms).",
                action=action_verb,
                ver=record.api_version,
                items=record.total_items,
                fields=record.fields_count,
                ms=record.last_latency_ms,
            )
        )
        return self.browse(record.id)

    def action_sync_now(self):
        """Refresh live aggregated metrics for the selected inventory record(s)."""
        self.ensure_one()
        sudo_rec = self.sudo()
        if not sudo_rec.endpoint_url or not sudo_rec.api_token:
            raise UserError(
                _("Missing API connection details. Re-import this inventory with a valid token.")
            )

        try:
            payload, latency_ms = InventoryHubApiClient.fetch_inventory_summary(
                sudo_rec.endpoint_url,
                sudo_rec.api_token,
            )
            self.upsert_from_payload(
                endpoint_url=sudo_rec.endpoint_url,
                api_token=sudo_rec.api_token,
                payload=payload,
                latency_ms=latency_ms,
            )
        except InventoryHubApiError as exc:
            sudo_rec.write({"sync_state": "error", "last_error": str(exc)})
            sudo_rec.message_post(body=_("Live sync failed: %s", str(exc)))
            return {
                "type": "ir.actions.client",
                "tag": "display_notification",
                "params": {
                    "title": _("Sync Failed"),
                    "message": str(exc),
                    "type": "danger",
                    "sticky": True,
                },
            }

        return {
            "type": "ir.actions.client",
            "tag": "display_notification",
            "params": {
                "title": _("Live Sync Complete"),
                "message": _(
                    "Updated '%(name)s' in %(ms)s ms.",
                    name=self.name,
                    ms=sudo_rec.last_latency_ms,
                ),
                "type": "success",
                "sticky": False,
                "next": {"type": "ir.actions.client", "tag": "soft_reload"},
            },
        }

    def action_view_fields(self):
        """Smart button action to drill down into field-level analytics."""
        self.ensure_one()
        return {
            "name": _("Field Analytics — %s", self.name),
            "type": "ir.actions.act_window",
            "res_model": "inventoryhub.field",
            "view_mode": "list,graph,pivot,form",
            "domain": [("inventory_id", "=", self.id)],
            "context": {"create": False, "edit": False},
        }

    def action_open_import_wizard(self):
        """Open the guided Import Inventory modal."""
        return {
            "name": _("Import Inventory from InventoryHub"),
            "type": "ir.actions.act_window",
            "res_model": "inventoryhub.import.wizard",
            "view_mode": "form",
            "target": "new",
        }

    @api.model
    def cron_sync_all_inventories(self):
        """Scheduled background job to refresh all connected InventoryHub registries."""
        inventories = self.sudo().search([("api_token", "!=", False)])
        for inv in inventories:
            try:
                payload, latency_ms = InventoryHubApiClient.fetch_inventory_summary(
                    inv.endpoint_url,
                    inv.api_token,
                )
                self.upsert_from_payload(
                    endpoint_url=inv.endpoint_url,
                    api_token=inv.api_token,
                    payload=payload,
                    latency_ms=latency_ms,
                )
            except InventoryHubApiError as exc:
                _logger.warning("Scheduled sync failed for inventory %s: %s", inv.name, exc)
                inv.write({"sync_state": "error", "last_error": str(exc)})