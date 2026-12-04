# -*- coding: utf-8 -*-
import logging
import time
from urllib.parse import urlparse

import requests

_logger = logging.getLogger(__name__)


class InventoryHubApiError(Exception):
    """Domain exception raised when fetching or validating InventoryHub API responses."""


class InventoryHubApiClient:
    """Stateless, resilient HTTP client for the InventoryHub v1 read-only API."""

    DEFAULT_TIMEOUT = (10, 40)  # (connect_timeout, read_timeout) for cloud cold starts
    USER_AGENT = "InventoryHub-Odoo-Viewer/18.0"

    @classmethod
    def fetch_inventory_summary(cls, endpoint_url, api_token):
        """Fetch aggregated inventory analytics using Bearer token authentication.

        Returns:
            tuple[dict, int]: (validated_payload, latency_ms)
        """
        clean_url = cls._validate_endpoint_url(endpoint_url)
        clean_token = cls._validate_token(api_token)

        headers = {
            "Authorization": f"Bearer {clean_token}",
            "Accept": "application/json",
            "User-Agent": cls.USER_AGENT,
        }

        started = time.perf_counter()
        try:
            response = requests.get(
                clean_url,
                headers=headers,
                timeout=cls.DEFAULT_TIMEOUT,
            )
        except requests.exceptions.Timeout as exc:
            _logger.warning("InventoryHub API timeout for %s: %s", clean_url, exc)
            raise InventoryHubApiError(
                "The InventoryHub server timed out. If it is waking up from idle on Render, "
                "please retry in a few seconds."
            ) from exc
        except requests.exceptions.ConnectionError as exc:
            _logger.warning("InventoryHub API connection error for %s: %s", clean_url, exc)
            raise InventoryHubApiError(
                "Could not reach the InventoryHub server. Verify the endpoint URL and network connectivity."
            ) from exc
        except requests.exceptions.RequestException as exc:
            _logger.exception("Unexpected HTTP error calling InventoryHub API")
            raise InventoryHubApiError(f"Network error while contacting InventoryHub: {exc}") from exc

        latency_ms = int((time.perf_counter() - started) * 1000)
        payload = cls._parse_and_validate_response(response)
        return payload, latency_ms

    @staticmethod
    def _validate_endpoint_url(endpoint_url):
        url = (endpoint_url or "").strip()
        if not url:
            raise InventoryHubApiError("API Endpoint URL is required.")

        parsed = urlparse(url)
        if parsed.scheme not in ("http", "https") or not parsed.netloc:
            raise InventoryHubApiError(
                "Endpoint URL must be a valid HTTP or HTTPS address "
                "(e.g. https://inventory-hub-pj8h.onrender.com/api/v1/inventory_summary)."
            )
        return url

    @staticmethod
    def _validate_token(api_token):
        token = (api_token or "").strip()
        if token.lower().startswith("bearer "):
            token = token[7:].strip()
        if not token:
            raise InventoryHubApiError("Inventory API Token is required.")
        return token

    @classmethod
    def _parse_and_validate_response(cls, response):
        status = response.status_code

        if status == 401:
            raise InventoryHubApiError(
                "Authentication failed (HTTP 401). Your API token is invalid, rotated, or revoked."
            )
        if status == 403:
            raise InventoryHubApiError("Access denied (HTTP 403) by the InventoryHub API.")
        if status == 404:
            raise InventoryHubApiError(
                "API endpoint not found (HTTP 404). Confirm the URL ends with /api/v1/inventory_summary."
            )
        if status == 429:
            raise InventoryHubApiError("Rate limit exceeded (HTTP 429). Wait briefly and try again.")
        if status >= 500:
            raise InventoryHubApiError(
                f"InventoryHub server returned an internal error (HTTP {status}). Please retry shortly."
            )
        if status != 200:
            raise InventoryHubApiError(f"Unexpected response status from InventoryHub: HTTP {status}.")

        try:
            data = response.json()
        except ValueError as exc:
            raise InventoryHubApiError(
                "InventoryHub returned a non-JSON response. Verify the endpoint URL."
            ) from exc

        if not isinstance(data, dict):
            raise InventoryHubApiError("Invalid payload format: expected a JSON object.")

        missing_keys = [key for key in ("inventory", "summary", "fields") if key not in data]
        if missing_keys:
            raise InventoryHubApiError(
                f"Incomplete API payload: missing required keys ({', '.join(missing_keys)})."
            )

        if not isinstance(data["inventory"], dict) or not data["inventory"].get("id"):
            raise InventoryHubApiError("Invalid payload: inventory metadata or ID is missing.")

        if not isinstance(data["fields"], list):
            raise InventoryHubApiError("Invalid payload: fields must be a list.")

        return data