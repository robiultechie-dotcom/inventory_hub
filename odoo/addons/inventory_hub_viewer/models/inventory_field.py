# -*- coding: utf-8 -*-
from urllib.parse import unquote, urlparse

from odoo import _, api, fields, models


class InventoryHubField(models.Model):
    _name = "inventoryhub.field"
    _description = "InventoryHub Custom Field Analytics"
    _order = "inventory_id, position asc, id asc"

    inventory_id = fields.Many2one(
        "inventoryhub.inventory",
        string="Inventory",
        required=True,
        ondelete="cascade",
        index=True,
    )
    external_field_id = fields.Integer(string="External Field ID", index=True)
    name = fields.Char(string="Field Name", required=True)
    field_type = fields.Selection(
        [
            ("int", "Numeric"),
            ("string", "Text"),
            ("select", "Dropdown"),
            ("link", "Link"),
            ("text", "Long Text"),
            ("bool", "Boolean"),
        ],
        string="Type",
        required=True,
        index=True,
    )
    field_type_label = fields.Char(string="Type Label")
    description = fields.Text(string="Description")
    position = fields.Integer(string="Order", default=1)
    show_in_table = fields.Boolean(string="Shown in Table", default=False)

    # Common coverage metrics
    populated_count = fields.Integer(string="Populated Items", default=0)
    fill_rate_percent = fields.Float(string="Fill Rate (%)", digits=(5, 2), default=0.0)

    # Numeric metrics
    has_numeric_data = fields.Boolean(string="Has Numeric Data", default=False)
    numeric_sum = fields.Float(string="Sum", digits=(16, 2), default=0.0)
    numeric_average = fields.Float(string="Average", digits=(16, 2), default=0.0)
    numeric_min = fields.Float(string="Min", digits=(16, 2), default=0.0)
    numeric_max = fields.Float(string="Max", digits=(16, 2), default=0.0)
    numeric_range = fields.Float(string="Range", digits=(16, 2), default=0.0)

    # Categorical metrics
    distinct_count = fields.Integer(string="Distinct Values", default=0)
    top_value_ids = fields.One2many(
        "inventoryhub.top.value",
        "field_id",
        string="Top Values",
    )

    # Text metrics
    has_text_data = fields.Boolean(string="Has Text Data", default=False)
    text_average_length = fields.Float(string="Avg. Length (chars)", digits=(10, 1), default=0.0)

    # Boolean metrics
    boolean_true_count = fields.Integer(string="True Count", default=0)
    boolean_false_count = fields.Integer(string="False Count", default=0)
    boolean_true_percentage = fields.Float(string="True Rate (%)", digits=(5, 2), default=0.0)

    # Executive one-line summary for overview tables
    metric_highlight = fields.Char(
        string="Key Insight",
        compute="_compute_metric_highlight",
        store=True,
    )

    @staticmethod
    def _format_compact_value(value):
        """Format long URLs as clean filenames and truncate overly long strings."""
        text = (value or "").strip()
        if text.startswith(("http://", "https://")):
            parsed = urlparse(text)
            path_parts = [part for part in parsed.path.split("/") if part]
            filename = unquote(path_parts[-1]) if path_parts else ""
            text = filename or parsed.netloc or text
        if len(text) > 36:
            text = f"{text[:33]}…"
        return text

    @api.depends(
        "field_type",
        "populated_count",
        "has_numeric_data",
        "numeric_average",
        "numeric_min",
        "numeric_max",
        "distinct_count",
        "top_value_ids.value_label",
        "top_value_ids.percentage",
        "has_text_data",
        "text_average_length",
        "boolean_true_count",
        "boolean_false_count",
        "boolean_true_percentage",
    )
    def _compute_metric_highlight(self):
        for rec in self:
            if rec.populated_count <= 0:
                rec.metric_highlight = _("No values recorded yet")
                continue

            if rec.field_type == "int" and rec.has_numeric_data:
                rec.metric_highlight = (
                    f"Avg {rec.numeric_average:,.2f}  |  "
                    f"Min {rec.numeric_min:,.2f} – Max {rec.numeric_max:,.2f}"
                )
            elif rec.field_type in ("string", "select", "link"):
                top = rec.top_value_ids.sorted("rank")[:1]
                if top:
                    compact_label = self._format_compact_value(top.value_label)
                    rec.metric_highlight = (
                        f"Top: {compact_label} ({top.percentage:.1f}%)  |  "
                        f"{rec.distinct_count} unique"
                    )
                else:
                    rec.metric_highlight = f"{rec.distinct_count} unique values"
            elif rec.field_type == "text" and rec.has_text_data:
                rec.metric_highlight = f"Avg {rec.text_average_length:.1f} chars"
            elif rec.field_type == "bool":
                rec.metric_highlight = (
                    f"True {rec.boolean_true_percentage:.1f}% "
                    f"({rec.boolean_true_count} Yes / {rec.boolean_false_count} No)"
                )
            else:
                rec.metric_highlight = f"{rec.populated_count} populated"