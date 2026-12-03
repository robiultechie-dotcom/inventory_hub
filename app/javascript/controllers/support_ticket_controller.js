import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "sourceLinkInput",
    "sourceLinkDisplay",
    "summaryInput",
    "charCounter",
    "submitBtn"
  ]

  static values = {
    submittingLabel: { type: String, default: "Uploading ticket..." },
    maxLength: { type: Number, default: 2000 }
  }

  connect() {
    this.isSubmitting = false
    this.handleModalShow = () => this.syncContext()
    this.handleModalShown = () => {
      if (this.hasSummaryInputTarget) this.summaryInputTarget.focus()
    }

    this.element.addEventListener("show.bs.modal", this.handleModalShow)
    this.element.addEventListener("shown.bs.modal", this.handleModalShown)
    this.syncContext()
  }

  disconnect() {
    this.element.removeEventListener("show.bs.modal", this.handleModalShow)
    this.element.removeEventListener("shown.bs.modal", this.handleModalShown)
  }

  syncContext() {
    const currentUrl = window.location.href

    if (this.hasSourceLinkInputTarget) {
      this.sourceLinkInputTarget.value = currentUrl
    }

    if (this.hasSourceLinkDisplayTarget) {
      this.sourceLinkDisplayTarget.textContent = currentUrl
      this.sourceLinkDisplayTarget.title = currentUrl
    }

    this.isSubmitting = false
    if (this.hasSubmitBtnTarget && this.submitBtnTarget.dataset.originalHtml) {
      this.submitBtnTarget.disabled = false
      this.submitBtnTarget.innerHTML = this.submitBtnTarget.dataset.originalHtml
    }

    this.updateCounter()
  }

  updateCounter() {
    if (!this.hasSummaryInputTarget || !this.hasCharCounterTarget) return

    const len = this.summaryInputTarget.value.length
    const max = this.maxLengthValue
    this.charCounterTarget.textContent = `${len} / ${max}`

    this.charCounterTarget.classList.remove("text-secondary", "text-warning-emphasis", "text-danger")
    if (len >= max) {
      this.charCounterTarget.classList.add("text-danger")
    } else if (len >= Math.floor(max * 0.9)) {
      this.charCounterTarget.classList.add("text-warning-emphasis")
    } else {
      this.charCounterTarget.classList.add("text-secondary")
    }
  }

  handleSubmit(event) {
    if (this.isSubmitting) {
      event.preventDefault()
      return
    }

    if (this.hasSummaryInputTarget && this.summaryInputTarget.value.trim().length === 0) {
      event.preventDefault()
      this.summaryInputTarget.value = ""
      this.summaryInputTarget.focus()
      this.summaryInputTarget.reportValidity()
      this.updateCounter()
      return
    }

    if (this.hasSourceLinkInputTarget) {
      this.sourceLinkInputTarget.value = window.location.href
    }

    this.isSubmitting = true
    if (this.hasSubmitBtnTarget) {
      if (!this.submitBtnTarget.dataset.originalHtml) {
        this.submitBtnTarget.dataset.originalHtml = this.submitBtnTarget.innerHTML
      }
      this.submitBtnTarget.disabled = true
      this.submitBtnTarget.textContent = ""

      const spinner = document.createElement("span")
      spinner.className = "spinner-border spinner-border-sm me-1.5"
      spinner.setAttribute("role", "status")
      spinner.setAttribute("aria-hidden", "true")
      this.submitBtnTarget.append(spinner, document.createTextNode(this.submittingLabelValue))
    }
  }
}