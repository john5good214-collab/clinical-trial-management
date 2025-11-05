;; Clinical Trial Coordinator Contract
;; Manages trial enrollment, consent, data collection, adverse events, and compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-consent-required (err u105))

;; Data Variables
(define-data-var trial-protocol-id (string-ascii 50) "TRIAL-PROTO-001")
(define-data-var total-participants uint u0)
(define-data-var total-adverse-events uint u0)

;; Participant enrollment status
(define-map participants
  { participant-id: uint }
  {
    enrolled: bool,
    enrollment-date: uint,
    site-id: (string-ascii 20),
    status: (string-ascii 20),
    consent-version: uint
  }
)

;; Informed consent records
(define-map consent-records
  { participant-id: uint, version: uint }
  {
    consented: bool,
    consent-date: uint,
    consent-form-hash: (buff 32),
    withdrawn: bool,
    withdrawal-date: (optional uint)
  }
)

;; Clinical data collection
(define-map clinical-data
  { participant-id: uint, visit-number: uint }
  {
    data-hash: (buff 32),
    collection-date: uint,
    data-type: (string-ascii 30),
    verified: bool,
    verifier: (optional principal)
  }
)

;; Adverse event reports
(define-map adverse-events
  { event-id: uint }
  {
    participant-id: uint,
    severity: (string-ascii 20),
    report-date: uint,
    description-hash: (buff 32),
    resolved: bool,
    resolution-date: (optional uint),
    reporter: principal
  }
)

;; Compliance tracking
(define-map compliance-records
  { record-id: uint }
  {
    record-type: (string-ascii 30),
    status: (string-ascii 20),
    submission-date: uint,
    authority: (string-ascii 50),
    approval-status: bool
  }
)

;; Site coordinator authorization
(define-map authorized-coordinators
  { coordinator: principal }
  { authorized: bool, site-id: (string-ascii 20) }
)

;; Read-only functions

(define-read-only (get-participant (participant-id uint))
  (ok (map-get? participants { participant-id: participant-id }))
)

(define-read-only (get-consent-record (participant-id uint) (version uint))
  (ok (map-get? consent-records { participant-id: participant-id, version: version }))
)

(define-read-only (get-clinical-data (participant-id uint) (visit-number uint))
  (ok (map-get? clinical-data { participant-id: participant-id, visit-number: visit-number }))
)

(define-read-only (get-adverse-event (event-id uint))
  (ok (map-get? adverse-events { event-id: event-id }))
)

(define-read-only (get-compliance-record (record-id uint))
  (ok (map-get? compliance-records { record-id: record-id }))
)

(define-read-only (get-total-participants)
  (ok (var-get total-participants))
)

(define-read-only (get-total-adverse-events)
  (ok (var-get total-adverse-events))
)

(define-read-only (is-coordinator-authorized (coordinator principal))
  (ok (default-to false (get authorized (map-get? authorized-coordinators { coordinator: coordinator }))))
)

;; Authorization check
(define-private (is-authorized)
  (or 
    (is-eq tx-sender contract-owner)
    (default-to false (get authorized (map-get? authorized-coordinators { coordinator: tx-sender })))
  )
)

;; Public functions

;; Authorize site coordinator
(define-public (authorize-coordinator (coordinator principal) (site-id (string-ascii 20)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-coordinators
      { coordinator: coordinator }
      { authorized: true, site-id: site-id }
    ))
  )
)

;; Enroll participant
(define-public (enroll-participant (participant-id uint) (site-id (string-ascii 20)))
  (begin
    (asserts! (is-authorized) err-unauthorized)
    (asserts! (is-none (map-get? participants { participant-id: participant-id })) err-already-exists)
    (map-set participants
      { participant-id: participant-id }
      {
        enrolled: true,
        enrollment-date: stacks-block-height,
        site-id: site-id,
        status: "active",
        consent-version: u0
      }
    )
    (var-set total-participants (+ (var-get total-participants) u1))
    (ok true)
  )
)

;; Record informed consent
(define-public (record-consent (participant-id uint) (version uint) (consent-form-hash (buff 32)))
  (begin
    (asserts! (is-authorized) err-unauthorized)
    (asserts! (is-some (map-get? participants { participant-id: participant-id })) err-not-found)
    (map-set consent-records
      { participant-id: participant-id, version: version }
      {
        consented: true,
        consent-date: stacks-block-height,
        consent-form-hash: consent-form-hash,
        withdrawn: false,
        withdrawal-date: none
      }
    )
    (map-set participants
      { participant-id: participant-id }
      (merge 
        (unwrap-panic (map-get? participants { participant-id: participant-id }))
        { consent-version: version }
      )
    )
    (ok true)
  )
)

;; Withdraw consent
(define-public (withdraw-consent (participant-id uint) (version uint))
  (let 
    (
      (consent-record (unwrap! (map-get? consent-records { participant-id: participant-id, version: version }) err-not-found))
    )
    (asserts! (is-authorized) err-unauthorized)
    (map-set consent-records
      { participant-id: participant-id, version: version }
      (merge consent-record { withdrawn: true, withdrawal-date: (some stacks-block-height) })
    )
    (ok true)
  )
)

;; Submit clinical data
(define-public (submit-clinical-data (participant-id uint) (visit-number uint) (data-hash (buff 32)) (data-type (string-ascii 30)))
  (begin
    (asserts! (is-authorized) err-unauthorized)
    (asserts! (is-some (map-get? participants { participant-id: participant-id })) err-not-found)
    (map-set clinical-data
      { participant-id: participant-id, visit-number: visit-number }
      {
        data-hash: data-hash,
        collection-date: stacks-block-height,
        data-type: data-type,
        verified: false,
        verifier: none
      }
    )
    (ok true)
  )
)

;; Verify clinical data
(define-public (verify-clinical-data (participant-id uint) (visit-number uint))
  (let
    (
      (data-record (unwrap! (map-get? clinical-data { participant-id: participant-id, visit-number: visit-number }) err-not-found))
    )
    (asserts! (is-authorized) err-unauthorized)
    (map-set clinical-data
      { participant-id: participant-id, visit-number: visit-number }
      (merge data-record { verified: true, verifier: (some tx-sender) })
    )
    (ok true)
  )
)

;; Report adverse event
(define-public (report-adverse-event (participant-id uint) (severity (string-ascii 20)) (description-hash (buff 32)))
  (let
    (
      (event-id (+ (var-get total-adverse-events) u1))
    )
    (asserts! (is-authorized) err-unauthorized)
    (asserts! (is-some (map-get? participants { participant-id: participant-id })) err-not-found)
    (map-set adverse-events
      { event-id: event-id }
      {
        participant-id: participant-id,
        severity: severity,
        report-date: stacks-block-height,
        description-hash: description-hash,
        resolved: false,
        resolution-date: none,
        reporter: tx-sender
      }
    )
    (var-set total-adverse-events event-id)
    (ok event-id)
  )
)

;; Resolve adverse event
(define-public (resolve-adverse-event (event-id uint))
  (let
    (
      (event (unwrap! (map-get? adverse-events { event-id: event-id }) err-not-found))
    )
    (asserts! (is-authorized) err-unauthorized)
    (map-set adverse-events
      { event-id: event-id }
      (merge event { resolved: true, resolution-date: (some stacks-block-height) })
    )
    (ok true)
  )
)

;; Update compliance status
(define-public (update-compliance-status (record-id uint) (record-type (string-ascii 30)) (status (string-ascii 20)) (authority (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set compliance-records
      { record-id: record-id }
      {
        record-type: record-type,
        status: status,
        submission-date: stacks-block-height,
        authority: authority,
        approval-status: false
      }
    )
    (ok true)
  )
)

;; Approve compliance record
(define-public (approve-compliance (record-id uint))
  (let
    (
      (record (unwrap! (map-get? compliance-records { record-id: record-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set compliance-records
      { record-id: record-id }
      (merge record { approval-status: true })
    )
    (ok true)
  )
)

;; Update participant status
(define-public (update-participant-status (participant-id uint) (new-status (string-ascii 20)))
  (let
    (
      (participant (unwrap! (map-get? participants { participant-id: participant-id }) err-not-found))
    )
    (asserts! (is-authorized) err-unauthorized)
    (map-set participants
      { participant-id: participant-id }
      (merge participant { status: new-status })
    )
    (ok true)
  )
)

;; title: trial-coordinator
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

