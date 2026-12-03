import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["form", "submitBtn", "btnLabel", "btnSpinner", "errorBox", "errorText", "successBox", "successText"]

  async submit(event) {
    event.preventDefault()

    this.hideAlerts()
    this.setLoading(true)

    const form = this.formTarget
    const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content

    try {
      const response = await fetch(form.action, {
        method: "POST",
        headers: {
          "Accept": "application/json",
          "X-CSRF-Token": csrfToken
        },
        body: new FormData(form)
      })

      const data = await response.json()

      if (!response.ok) {
        this.showError(data.error || "Unable to sync with Salesforce CRM.")
        this.setLoading(false)
        return
      }

      this.showSuccess(data.message || "Synced to Salesforce CRM!")
      setTimeout(() => {
        window.location.reload()
      }, 900)
    } catch (_error) {
      this.showError("Network error while contacting the server. Please try again.")
      this.setLoading(false)
    }
  }

  setLoading(isLoading) {
    this.submitBtnTarget.disabled = isLoading
    this.btnLabelTarget.classList.toggle("d-none", isLoading)
    this.btnSpinnerTarget.classList.toggle("d-none", !isLoading)
  }

  hideAlerts() {
    this.errorBoxTarget.classList.add("d-none")
    this.errorBoxTarget.classList.remove("d-flex")
    this.successBoxTarget.classList.add("d-none")
    this.successBoxTarget.classList.remove("d-flex")
  }

  showError(message) {
    this.errorTextTarget.textContent = message
    this.errorBoxTarget.classList.remove("d-none")
    this.errorBoxTarget.classList.add("d-flex")
  }

  showSuccess(message) {
    this.successTextTarget.textContent = message
    this.successBoxTarget.classList.remove("d-none")
    this.successBoxTarget.classList.add("d-flex")
  }
}