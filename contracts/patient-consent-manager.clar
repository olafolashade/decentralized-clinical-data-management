;; Patient Consent Manager Contract
;; Manages patient consent for clinical trials with regulatory compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-data (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-consent-withdrawn (err u104))
(define-constant err-consent-expired (err u105))

;; Consent status constants
(define-constant consent-active "active")
(define-constant consent-withdrawn "withdrawn")
(define-constant consent-expired "expired")
(define-constant consent-pending "pending")

;; Consent categories
(define-constant category-general "general")
(define-constant category-genetic "genetic")
(define-constant category-imaging "imaging")
(define-constant category-biosamples "biosamples")
(define-constant category-followup "followup")

;; Data Variables
(define-data-var platform-active bool true)
(define-data-var total-consents uint u0)
(define-data-var total-patients uint u0)
(define-data-var next-consent-id uint u1)
(define-data-var next-patient-id uint u1)

;; Data Maps
;; Patient registry with demographic and enrollment information
(define-map patient-registry
  { patient-id: uint }
  {
    patient-hash: (buff 32),
    enrollment-date: uint,
    study-protocol: (string-ascii 50),
    site-id: (string-ascii 30),
    investigator: principal,
    active-status: bool,
    privacy-level: (string-ascii 20),
    contact-preferences: (string-ascii 100)
  }
)

;; Consent records with detailed tracking
(define-map consent-records
  { consent-id: uint }
  {
    patient-id: uint,
    consent-category: (string-ascii 30),
    consent-version: (string-ascii 20),
    consent-date: uint,
    consent-status: (string-ascii 20),
    expiry-date: (optional uint),
    withdrawal-date: (optional uint),
    witness: (optional principal),
    consent-hash: (buff 32),
    language-code: (string-ascii 5)
  }
)

;; Consent categories and permissions
(define-map consent-permissions
  { patient-id: uint, category: (string-ascii 30) }
  {
    permission-granted: bool,
    grant-date: uint,
    expiry-date: (optional uint),
    specific-permissions: (list 10 (string-ascii 50)),
    restrictions: (list 5 (string-ascii 100)),
    last-updated: uint
  }
)

;; Consent withdrawal records
(define-map withdrawal-records
  { patient-id: uint, withdrawal-id: uint }
  {
    withdrawal-date: uint,
    withdrawal-reason: (string-ascii 200),
    affected-categories: (list 10 (string-ascii 30)),
    data-deletion-requested: bool,
    partial-withdrawal: bool,
    witness: (optional principal),
    processed: bool
  }
)

;; Data subject requests (GDPR compliance)
(define-map data-subject-requests
  { patient-id: uint, request-id: uint }
  {
    request-type: (string-ascii 30),
    request-date: uint,
    request-status: (string-ascii 20),
    completion-date: (optional uint),
    request-details: (string-ascii 300),
    response-provided: bool
  }
)

;; Consent audit trail
(define-map consent-audit-trail
  { consent-id: uint, audit-id: uint }
  {
    action-type: (string-ascii 30),
    action-date: uint,
    actor: principal,
    previous-status: (string-ascii 20),
    new-status: (string-ascii 20),
    reason: (string-ascii 200),
    system-generated: bool
  }
)

;; Consent form templates
(define-map consent-templates
  { template-id: uint }
  {
    template-name: (string-ascii 100),
    template-version: (string-ascii 20),
    study-protocol: (string-ascii 50),
    language-code: (string-ascii 5),
    template-hash: (buff 32),
    approval-date: uint,
    expiry-date: (optional uint),
    active: bool
  }
)

;; Public Functions

;; Register new patient
(define-public (register-patient
    (patient-hash (buff 32))
    (study-protocol (string-ascii 50))
    (site-id (string-ascii 30))
    (investigator principal)
    (privacy-level (string-ascii 20))
    (contact-preferences (string-ascii 100))
  )
  (let (
    (patient-id (var-get next-patient-id))
  )
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    (asserts! (> (len study-protocol) u0) err-invalid-data)
    (asserts! (> (len site-id) u0) err-invalid-data)
    
    (map-set patient-registry
      { patient-id: patient-id }
      {
        patient-hash: patient-hash,
        enrollment-date: block-height,
        study-protocol: study-protocol,
        site-id: site-id,
        investigator: investigator,
        active-status: true,
        privacy-level: privacy-level,
        contact-preferences: contact-preferences
      }
    )
    
    (var-set next-patient-id (+ patient-id u1))
    (var-set total-patients (+ (var-get total-patients) u1))
    
    (ok patient-id)
  )
)

;; Record patient consent
(define-public (record-consent
    (patient-id uint)
    (consent-category (string-ascii 30))
    (consent-version (string-ascii 20))
    (expiry-blocks (optional uint))
    (witness (optional principal))
    (consent-hash (buff 32))
    (language-code (string-ascii 5))
  )
  (let (
    (consent-id (var-get next-consent-id))
    (patient-data (unwrap! (map-get? patient-registry { patient-id: patient-id }) err-not-found))
    (expiry-date (match expiry-blocks blocks (some (+ block-height blocks)) none))
  )
    (asserts! (get active-status patient-data) err-unauthorized)
    (asserts! (> (len consent-category) u0) err-invalid-data)
    
    ;; Record the consent
    (map-set consent-records
      { consent-id: consent-id }
      {
        patient-id: patient-id,
        consent-category: consent-category,
        consent-version: consent-version,
        consent-date: block-height,
        consent-status: consent-active,
        expiry-date: expiry-date,
        withdrawal-date: none,
        witness: witness,
        consent-hash: consent-hash,
        language-code: language-code
      }
    )
    
    ;; Update consent permissions
    (map-set consent-permissions
      { patient-id: patient-id, category: consent-category }
      {
        permission-granted: true,
        grant-date: block-height,
        expiry-date: expiry-date,
        specific-permissions: (list),
        restrictions: (list),
        last-updated: block-height
      }
    )
    
    ;; Create audit trail entry
    (map-set consent-audit-trail
      { consent-id: consent-id, audit-id: u1 }
      {
        action-type: "consent-granted",
        action-date: block-height,
        actor: tx-sender,
        previous-status: "none",
        new-status: consent-active,
        reason: "Initial consent provided",
        system-generated: false
      }
    )
    
    (var-set next-consent-id (+ consent-id u1))
    (var-set total-consents (+ (var-get total-consents) u1))
    
    (ok consent-id)
  )
)

;; Withdraw patient consent
(define-public (withdraw-consent
    (patient-id uint)
    (withdrawal-id uint)
    (withdrawal-reason (string-ascii 200))
    (affected-categories (list 10 (string-ascii 30)))
    (data-deletion-requested bool)
    (partial-withdrawal bool)
    (witness (optional principal))
  )
  (let (
    (patient-data (unwrap! (map-get? patient-registry { patient-id: patient-id }) err-not-found))
  )
    (asserts! (get active-status patient-data) err-unauthorized)
    (asserts! (> (len withdrawal-reason) u0) err-invalid-data)
    
    ;; Record withdrawal
    (map-set withdrawal-records
      { patient-id: patient-id, withdrawal-id: withdrawal-id }
      {
        withdrawal-date: block-height,
        withdrawal-reason: withdrawal-reason,
        affected-categories: affected-categories,
        data-deletion-requested: data-deletion-requested,
        partial-withdrawal: partial-withdrawal,
        witness: witness,
        processed: false
      }
    )
    
    ;; Update consent permissions for affected categories
    (update-consent-permissions patient-id affected-categories)
    
    (ok withdrawal-id)
  )
)

;; Process data subject request
(define-public (process-data-subject-request
    (patient-id uint)
    (request-id uint)
    (request-type (string-ascii 30))
    (request-details (string-ascii 300))
  )
  (let (
    (patient-data (unwrap! (map-get? patient-registry { patient-id: patient-id }) err-not-found))
  )
    (asserts! (get active-status patient-data) err-unauthorized)
    (asserts! (> (len request-type) u0) err-invalid-data)
    
    (map-set data-subject-requests
      { patient-id: patient-id, request-id: request-id }
      {
        request-type: request-type,
        request-date: block-height,
        request-status: "submitted",
        completion-date: none,
        request-details: request-details,
        response-provided: false
      }
    )
    
    (ok request-id)
  )
)

;; Update consent status
(define-public (update-consent-status
    (consent-id uint)
    (new-status (string-ascii 20))
    (reason (string-ascii 200))
  )
  (let (
    (consent-data (unwrap! (map-get? consent-records { consent-id: consent-id }) err-not-found))
    (current-status (get consent-status consent-data))
    (audit-id (+ u1 (get-audit-count consent-id)))
  )
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    
    ;; Update consent record
    (map-set consent-records
      { consent-id: consent-id }
      (merge consent-data {
        consent-status: new-status,
        withdrawal-date: (if (is-eq new-status consent-withdrawn) (some block-height) none)
      })
    )
    
    ;; Create audit trail entry
    (map-set consent-audit-trail
      { consent-id: consent-id, audit-id: audit-id }
      {
        action-type: "status-update",
        action-date: block-height,
        actor: tx-sender,
        previous-status: current-status,
        new-status: new-status,
        reason: reason,
        system-generated: false
      }
    )
    
    (ok new-status)
  )
)

;; Register consent template
(define-public (register-consent-template
    (template-id uint)
    (template-name (string-ascii 100))
    (template-version (string-ascii 20))
    (study-protocol (string-ascii 50))
    (language-code (string-ascii 5))
    (template-hash (buff 32))
    (expiry-blocks (optional uint))
  )
  (begin
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    (asserts! (> (len template-name) u0) err-invalid-data)
    
    (map-set consent-templates
      { template-id: template-id }
      {
        template-name: template-name,
        template-version: template-version,
        study-protocol: study-protocol,
        language-code: language-code,
        template-hash: template-hash,
        approval-date: block-height,
        expiry-date: (match expiry-blocks blocks (some (+ block-height blocks)) none),
        active: true
      }
    )
    
    (ok template-id)
  )
)

;; Read-only Functions

;; Get patient information
(define-read-only (get-patient-info (patient-id uint))
  (map-get? patient-registry { patient-id: patient-id })
)

;; Get consent record
(define-read-only (get-consent-record (consent-id uint))
  (map-get? consent-records { consent-id: consent-id })
)

;; Get consent permissions
(define-read-only (get-consent-permissions (patient-id uint) (category (string-ascii 30)))
  (map-get? consent-permissions { patient-id: patient-id, category: category })
)

;; Get withdrawal record
(define-read-only (get-withdrawal-record (patient-id uint) (withdrawal-id uint))
  (map-get? withdrawal-records { patient-id: patient-id, withdrawal-id: withdrawal-id })
)

;; Get data subject request
(define-read-only (get-data-subject-request (patient-id uint) (request-id uint))
  (map-get? data-subject-requests { patient-id: patient-id, request-id: request-id })
)

;; Get audit trail entry
(define-read-only (get-audit-trail-entry (consent-id uint) (audit-id uint))
  (map-get? consent-audit-trail { consent-id: consent-id, audit-id: audit-id })
)

;; Get consent template
(define-read-only (get-consent-template (template-id uint))
  (map-get? consent-templates { template-id: template-id })
)

;; Check if consent is valid
(define-read-only (is-consent-valid (consent-id uint))
  (match (map-get? consent-records { consent-id: consent-id })
    consent-data
    (and 
      (is-eq (get consent-status consent-data) consent-active)
      (match (get expiry-date consent-data)
        expiry (> expiry block-height)
        true)
    )
    false
  )
)

;; Check consent for specific category
(define-read-only (has-valid-consent (patient-id uint) (category (string-ascii 30)))
  (match (map-get? consent-permissions { patient-id: patient-id, category: category })
    permission-data
    (and 
      (get permission-granted permission-data)
      (match (get expiry-date permission-data)
        expiry (> expiry block-height)
        true)
    )
    false
  )
)

;; Get audit count for consent
(define-read-only (get-audit-count (consent-id uint))
  ;; Simplified - in practice would iterate through audit entries
  u1
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-consents: (var-get total-consents),
    total-patients: (var-get total-patients),
    next-consent-id: (var-get next-consent-id),
    next-patient-id: (var-get next-patient-id),
    platform-active: (var-get platform-active)
  }
)

;; Private Functions

;; Update consent permissions for withdrawn categories
(define-private (update-consent-permissions (patient-id uint) (categories (list 10 (string-ascii 30))))
  (fold update-category-permission categories { patient-id: patient-id, success: true })
)

;; Helper function to update individual category permission
(define-private (update-category-permission (category (string-ascii 30)) (acc { patient-id: uint, success: bool }))
  (let (
    (patient-id (get patient-id acc))
  )
    (map-set consent-permissions
      { patient-id: patient-id, category: category }
      {
        permission-granted: false,
        grant-date: u0,
        expiry-date: none,
        specific-permissions: (list),
        restrictions: (list),
        last-updated: block-height
      }
    )
    acc
  )
)


;; title: patient-consent-manager
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

