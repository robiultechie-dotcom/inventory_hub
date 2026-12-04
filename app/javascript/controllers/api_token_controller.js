import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = {
    createUrl: String,
    destroyUrl: String,
    endpointUrl: String,
    token: String,
    generatedAt: String
  }

  static targets = [
    "inactiveState",
    "activeState",
    "statusBadge",
    "generatedAtLabel",
    "tokenDisplay",
    "toggleMaskBtn",
    "toggleMaskIcon",
    "curlPreview",
    "confirmPanel",
    "confirmTitle",
    "confirmMessage",
    "confirmActionBtn",
    "feedbackBanner",
    "feedbackText",
    "playgroundPanel",
    "playgroundStatus",
    "playgroundLatency",
    "playgroundOutput",
    "testBtn"
  ]

  connect() {
    this.revealed = false
    this.pendingAction = null
    this.renderState()
  }

  async generate() {
    await this.mutateToken("POST", this.createUrlValue, true)
  }

  requestRotate() {
    this.openConfirm(
      "rotate",
      "Rotate API Token?",
      "Generating a new token immediately invalidates the current one. Existing Odoo connections will need the new token.",
      "Rotate Token",
      "btn-warning"
    )
  }

  requestRevoke() {
    this.openConfirm(
      "revoke",
      "Revoke API Access?",
      "This immediately disables external API access for this inventory. Any Odoo sync using this token will return 401 Unauthorized.",
      "Revoke Token",
      "btn-danger"
    )
  }

  cancelConfirm() {
    this.pendingAction = null
    this.confirmPanelTarget.classList.add("d-none")
  }

  async executeConfirm() {
    const action = this.pendingAction
    this.cancelConfirm()

    if (action === "rotate") {
      await this.mutateToken("POST", this.createUrlValue, true)
    } else if (action === "revoke") {
      await this.mutateToken("DELETE", this.destroyUrlValue, false)
    }
  }

  toggleMask() {
    if (!this.tokenValue) return
    this.revealed = !this.revealed
    this.updateTokenDisplay()
  }

  async copyToken(event) {
    if (!this.tokenValue) return
    await this.copyText(this.tokenValue, event.currentTarget, "Copied")
  }

  async copyEndpoint(event) {
    await this.copyText(this.endpointUrlValue, event.currentTarget, "Copied")
  }

  async copyCurl(event) {
    const token = this.tokenValue || "<YOUR_API_TOKEN>"
    const snippet = this.buildCurlCommand(token)
    await this.copyText(snippet, event.currentTarget, "Copied")
  }

  async testEndpoint() {
    if (!this.tokenValue) return

    const button = this.testBtnTarget
    const originalHtml = button.innerHTML
    button.disabled = true
    button.innerHTML = '<span class="spinner-border spinner-border-sm me-1" role="status" aria-hidden="true"></span>Testing...'

    const startedAt = performance.now()
    try {
      const response = await fetch(this.endpointUrlValue, {
        method: "GET",
        headers: {
          "Accept": "application/json",
          "Authorization": `Bearer ${this.tokenValue}`
        }
      })

      const elapsedMs = Math.round(performance.now() - startedAt)
      const data = await response.json()

      this.playgroundPanelTarget.classList.remove("d-none")
      this.playgroundStatusTarget.textContent = `HTTP ${response.status} ${response.ok ? "OK" : "ERROR"}`
      this.playgroundStatusTarget.className = response.ok
        ? "badge rounded-pill bg-success-subtle text-success-emphasis border border-success-subtle"
        : "badge rounded-pill bg-danger-subtle text-danger-emphasis border border-danger-subtle"
      this.playgroundLatencyTarget.textContent = `${elapsedMs} ms`
      this.playgroundOutputTarget.textContent = JSON.stringify(data, null, 2)
    } catch (_error) {
      this.playgroundPanelTarget.classList.remove("d-none")
      this.playgroundStatusTarget.textContent = "NETWORK ERROR"
      this.playgroundStatusTarget.className = "badge rounded-pill bg-danger-subtle text-danger-emphasis border border-danger-subtle"
      this.playgroundLatencyTarget.textContent = "—"
      this.playgroundOutputTarget.textContent = "Unable to reach the API endpoint."
    } finally {
      button.disabled = false
      button.innerHTML = originalHtml
    }
  }

  async mutateToken(method, url, revealAfter) {
    this.hideFeedback()

    try {
      const response = await fetch(url, {
        method: method,
        headers: {
          "Accept": "application/json",
          "X-CSRF-Token": this.csrfToken()
        }
      })

      const payload = await response.json().catch(() => ({}))
      if (!response.ok) {
        this.showFeedback(payload.error || "Unable to update API token.", "danger")
        return
      }

      if (payload.status === "active") {
        this.tokenValue = payload.api_token || ""
        this.generatedAtValue = payload.generated_at || ""
        this.revealed = revealAfter
        this.playgroundPanelTarget.classList.add("d-none")
        this.renderState()
        this.showFeedback("API token is active. Copy it now and paste it into your Odoo viewer.", "success")
      } else {
        this.tokenValue = ""
        this.generatedAtValue = ""
        this.revealed = false
        this.playgroundPanelTarget.classList.add("d-none")
        this.renderState()
        this.showFeedback("API token revoked. External read access has been disabled.", "warning")
      }
    } catch (_error) {
      this.showFeedback("Network error while updating the API token. Please try again.", "danger")
    }
  }

  renderState() {
    const active = Boolean(this.tokenValue)

    this.inactiveStateTarget.classList.toggle("d-none", active)
    this.activeStateTarget.classList.toggle("d-none", !active)

    if (active) {
      this.statusBadgeTarget.className = "badge rounded-pill bg-success-subtle text-success-emphasis border border-success-subtle px-3 py-2 d-inline-flex align-items-center gap-2"
      this.statusBadgeTarget.innerHTML = '<span class="rounded-circle bg-success d-inline-block" style="width: 7px; height: 7px;"></span>Active'
      this.generatedAtLabelTarget.textContent = this.formatTimestamp(this.generatedAtValue)
      this.updateTokenDisplay()
    } else {
      this.statusBadgeTarget.className = "badge rounded-pill bg-secondary-subtle text-secondary-emphasis border px-3 py-2 d-inline-flex align-items-center gap-2"
      this.statusBadgeTarget.innerHTML = '<span class="rounded-circle bg-secondary d-inline-block" style="width: 7px; height: 7px;"></span>Inactive'
      this.curlPreviewTarget.textContent = this.buildCurlCommand("<YOUR_API_TOKEN>")
    }
  }

  updateTokenDisplay() {
    const token = this.tokenValue
    this.tokenDisplayTarget.textContent = this.revealed ? token : this.maskToken(token)
    this.toggleMaskIconTarget.className = this.revealed ? "bi bi-eye-slash" : "bi bi-eye"
    this.toggleMaskBtnTarget.setAttribute("title", this.revealed ? "Hide token" : "Reveal token")
    this.curlPreviewTarget.textContent = this.buildCurlCommand(this.revealed ? token : this.maskToken(token))
  }

  maskToken(token) {
    if (!token) return ""
    const prefix = token.slice(0, 11)
    const suffix = token.slice(-4)
    return `${prefix}••••••••••••••••••••••••${suffix}`
  }

  buildCurlCommand(tokenDisplay) {
    return `curl -s \\\n  -H "Authorization: Bearer ${tokenDisplay}" \\\n  -H "Accept: application/json" \\\n  "${this.endpointUrlValue}"`
  }

  openConfirm(action, title, message, buttonLabel, buttonClass) {
    this.pendingAction = action
    this.confirmTitleTarget.textContent = title
    this.confirmMessageTarget.textContent = message
    this.confirmActionBtnTarget.textContent = buttonLabel
    this.confirmActionBtnTarget.className = `btn btn-sm fw-semibold rounded-3 ${buttonClass}`
    this.confirmPanelTarget.classList.remove("d-none")
  }

  showFeedback(message, variant) {
    const classes = {
      success: "alert alert-success border-0 rounded-3 py-2 px-3 small d-flex align-items-center gap-2 mb-3",
      warning: "alert alert-warning border-0 rounded-3 py-2 px-3 small d-flex align-items-center gap-2 mb-3",
      danger: "alert alert-danger border-0 rounded-3 py-2 px-3 small d-flex align-items-center gap-2 mb-3"
    }
    this.feedbackBannerTarget.className = classes[variant] || classes.success
    this.feedbackTextTarget.textContent = message
  }

  hideFeedback() {
    this.feedbackBannerTarget.classList.add("d-none")
  }

  formatTimestamp(isoString) {
    if (!isoString) return "Just now"
    const parsed = new Date(isoString)
    if (Number.isNaN(parsed.getTime())) return isoString
    return parsed.toLocaleString(undefined, {
      year: "numeric",
      month: "short",
      day: "numeric",
      hour: "2-digit",
      minute: "2-digit"
    })
  }

  async copyText(text, button, copiedLabel) {
    try {
      await navigator.clipboard.writeText(text)
    } catch (_err) {
      const textarea = document.createElement("textarea")
      textarea.value = text
      textarea.setAttribute("readonly", "")
      textarea.style.position = "absolute"
      textarea.style.left = "-9999px"
      document.body.appendChild(textarea)
      textarea.select()
      document.execCommand("copy")
      document.body.removeChild(textarea)
    }

    const originalHtml = button.innerHTML
    button.innerHTML = `<i class="bi bi-check2 me-1"></i>${copiedLabel}`
    window.setTimeout(() => {
      button.innerHTML = originalHtml
    }, 1600)
  }

  csrfToken() {
    const meta = document.querySelector('meta[name="csrf-token"]')
    return meta ? meta.content : ""
  }
}