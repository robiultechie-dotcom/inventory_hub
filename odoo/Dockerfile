FROM odoo:18.0

USER root

COPY addons/inventory_hub_viewer /mnt/extra-addons/inventory_hub_viewer
COPY entrypoint-cloud.sh /usr/local/bin/entrypoint-cloud.sh

RUN sed -i 's/\r$//' /usr/local/bin/entrypoint-cloud.sh \
    && chmod +x /usr/local/bin/entrypoint-cloud.sh \
    && mkdir -p /etc/odoo /var/lib/odoo \
    && chown -R odoo:odoo /mnt/extra-addons /var/lib/odoo /etc/odoo \
    && chmod 775 /etc/odoo

EXPOSE 8069

ENTRYPOINT ["/usr/local/bin/entrypoint-cloud.sh"]