# -*- coding: utf-8 -*-
from odoo import fields, models


class InventoryHubTopValue(models.Model):
    _name = "inventoryhub.top.value"
    _description = "InventoryHub Categorical Top Value"
    _order = "field_id, rank asc, id asc"

    field_id = fields.Many2one(
        "inventoryhub.field",
        string="Custom Field",
        required=True,
        ondelete="cascade",
        index=True,
    )
    inventory_id = fields.Many2one(
        "inventoryhub.inventory",
        string="Inventory",
        related="field_id.inventory_id",
        store=True,
        index=True,
        readonly=True,
    )
    field_type = fields.Selection(
        related="field_id.field_type",
        store=True,
        readonly=True,
    )
    rank = fields.Integer(string="Rank", default=1)
    value_label = fields.Char(string="Value", required=True)
    occurrence_count = fields.Integer(string="Items Count", default=0)
    percentage = fields.Float(string="Share (%)", digits=(5, 2), default=0.0)