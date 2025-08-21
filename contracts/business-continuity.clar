;; Cyber Insurance Business Continuity Contract
;; Supports business continuity planning and disaster recovery coordination

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u500))
(define-constant ERR-INVALID-INPUT (err u501))
(define-constant ERR-PLAN-NOT-FOUND (err u502))
(define-constant ERR-RESOURCE-NOT-AVAILABLE (err u503))
(define-constant ERR-ACTIVATION-FAILED (err u504))

;; Priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-CRITICAL u4)

;; Data Variables
(define-data-var plan-counter uint u0)
(define-data-var resource-counter uint u0)
(define-data-var activation-counter uint u0)

;; Data Maps
(define-map continuity-plans
  { plan-id: uint }
  {
    organization: principal,
    plan-name: (string-ascii 100),
    plan-type: (string-ascii 50),
    rto-hours: uint, ;; Recovery Time Objective
    rpo-hours: uint, ;; Recovery Point Objective
    critical-systems: (list 20 (string-ascii 100)),
    dependencies: (list 10 (string-ascii 100)),
    recovery-procedures: (list 50 (string-ascii 200)),
    contact-list: (list 20 principal),
    last-updated: uint,
    last-tested: uint,
    status: (string-ascii 20)
  }
)

(define-map recovery-resources
  { resource-id: uint }
  {
    resource-type: (string-ascii 50),
    resource-name: (string-ascii 100),
    capacity: uint,
    location: (string-ascii 100),
    availability: bool,
    cost-per-hour: uint,
    provider: principal,
    specifications: (string-ascii 300)
  }
)

(define-map plan-activations
  { activation-id: uint }
  {
    plan-id: uint,
    incident-id: uint,
    activated-by: principal,
    activation-time: uint,
    estimated-duration: uint,
    actual-duration: (optional uint),
    resources-used: (list 10 uint),
    total-cost: uint,
    effectiveness-score: (optional uint),
    status: (string-ascii 20)
  }
)

(define-map recovery-metrics
  { plan-id: uint, test-id: uint }
  {
    test-date: uint,
    actual-rto: uint,
    actual-rpo: uint,
    systems-recovered: uint,
    systems-failed: uint,
    test-duration: uint,
    issues-identified: (list 10 (string-ascii 200)),
    recommendations: (list 10 (string-ascii 200))
  }
)

(define-map stakeholder-communications
  { activation-id: uint, communication-id: uint }
  {
    recipient: principal,
    message-type: (string-ascii 50),
    content: (string-ascii 500),
    sent-at: uint,
    acknowledged: bool,
    acknowledgment-time: (optional uint)
  }
)

;; Read-only functions
(define-read-only (get-continuity-plan (plan-id uint))
  (map-get? continuity-plans { plan-id: plan-id })
)

(define-read-only (get-recovery-resource (resource-id uint))
  (map-get? recovery-resources { resource-id: resource-id })
)

(define-read-only (get-plan-activation (activation-id uint))
  (map-get? plan-activations { activation-id: activation-id })
)

(define-read-only (get-recovery-metrics (plan-id uint) (test-id uint))
  (map-get? recovery-metrics { plan-id: plan-id, test-id: test-id })
)

(define-read-only (calculate-recovery-cost (resources-used (list 10 uint)) (duration uint))
  (fold calculate-resource-cost resources-used u0)
)

(define-read-only (is-plan-current (plan-id uint))
  (match (map-get? continuity-plans { plan-id: plan-id })
    plan
    (let
      (
        (last-updated (get last-updated plan))
        (last-tested (get last-tested plan))
        (update-threshold (- block-height u26280)) ;; ~6 months
        (test-threshold (- block-height u52560))   ;; ~1 year
      )
      (and (> last-updated update-threshold) (> last-tested test-threshold))
    )
    false
  )
)

;; Private functions
(define-private (calculate-resource-cost (resource-id uint) (accumulated-cost uint))
  (match (map-get? recovery-resources { resource-id: resource-id })
    resource
    (+ accumulated-cost (get cost-per-hour resource))
    accumulated-cost
  )
)

;; Public functions
(define-public (create-continuity-plan
  (organization principal)
  (plan-name (string-ascii 100))
  (plan-type (string-ascii 50))
  (rto-hours uint)
  (rpo-hours uint)
  (critical-systems (list 20 (string-ascii 100)))
  (dependencies (list 10 (string-ascii 100)))
  (recovery-procedures (list 50 (string-ascii 200)))
  (contact-list (list 20 principal)))
  (let
    (
      (plan-id (+ (var-get plan-counter) u1))
    )
    (asserts! (> rto-hours u0) ERR-INVALID-INPUT)
    (asserts! (> rpo-hours u0) ERR-INVALID-INPUT)
    (asserts! (<= rto-hours u8760) ERR-INVALID-INPUT) ;; Max 1 year RTO
    (asserts! (<= rpo-hours u168) ERR-INVALID-INPUT)  ;; Max 1 week RPO

    (map-set continuity-plans
      { plan-id: plan-id }
      {
        organization: organization,
        plan-name: plan-name,
        plan-type: plan-type,
        rto-hours: rto-hours,
        rpo-hours: rpo-hours,
        critical-systems: critical-systems,
        dependencies: dependencies,
        recovery-procedures: recovery-procedures,
        contact-list: contact-list,
        last-updated: block-height,
        last-tested: u0,
        status: "active"
      }
    )

    (var-set plan-counter plan-id)
    (ok plan-id)
  )
)

(define-public (register-recovery-resource
  (resource-type (string-ascii 50))
  (resource-name (string-ascii 100))
  (capacity uint)
  (location (string-ascii 100))
  (cost-per-hour uint)
  (specifications (string-ascii 300)))
  (let
    (
      (resource-id (+ (var-get resource-counter) u1))
    )
    (asserts! (> capacity u0) ERR-INVALID-INPUT)
    (asserts! (> cost-per-hour u0) ERR-INVALID-INPUT)

    (map-set recovery-resources
      { resource-id: resource-id }
      {
        resource-type: resource-type,
        resource-name: resource-name,
        capacity: capacity,
        location: location,
        availability: true,
        cost-per-hour: cost-per-hour,
        provider: tx-sender,
        specifications: specifications
      }
    )

    (var-set resource-counter resource-id)
    (ok resource-id)
  )
)

(define-public (activate-continuity-plan
  (plan-id uint)
  (incident-id uint)
  (estimated-duration uint)
  (resources-needed (list 10 uint)))
  (match (map-get? continuity-plans { plan-id: plan-id })
    plan
    (let
      (
        (activation-id (+ (var-get activation-counter) u1))
        (estimated-cost (calculate-recovery-cost resources-needed estimated-duration))
      )
      (asserts! (is-eq tx-sender (get organization plan)) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status plan) "active") ERR-INVALID-INPUT)
      (asserts! (> estimated-duration u0) ERR-INVALID-INPUT)

      (map-set plan-activations
        { activation-id: activation-id }
        {
          plan-id: plan-id,
          incident-id: incident-id,
          activated-by: tx-sender,
          activation-time: block-height,
          estimated-duration: estimated-duration,
          actual-duration: none,
          resources-used: resources-needed,
          total-cost: estimated-cost,
          effectiveness-score: none,
          status: "active"
        }
      )

      (var-set activation-counter activation-id)
      (ok activation-id)
    )
    ERR-PLAN-NOT-FOUND
  )
)

(define-public (update-plan-status (plan-id uint) (new-status (string-ascii 20)))
  (match (map-get? continuity-plans { plan-id: plan-id })
    plan
    (begin
      (asserts! (is-eq tx-sender (get organization plan)) ERR-NOT-AUTHORIZED)

      (map-set continuity-plans
        { plan-id: plan-id }
        (merge plan { status: new-status })
      )
      (ok true)
    )
    ERR-PLAN-NOT-FOUND
  )
)

(define-public (record-test-results
  (plan-id uint)
  (test-id uint)
  (actual-rto uint)
  (actual-rpo uint)
  (systems-recovered uint)
  (systems-failed uint)
  (test-duration uint)
  (issues-identified (list 10 (string-ascii 200)))
  (recommendations (list 10 (string-ascii 200))))
  (match (map-get? continuity-plans { plan-id: plan-id })
    plan
    (begin
      (asserts! (is-eq tx-sender (get organization plan)) ERR-NOT-AUTHORIZED)

      (map-set recovery-metrics
        { plan-id: plan-id, test-id: test-id }
        {
          test-date: block-height,
          actual-rto: actual-rto,
          actual-rpo: actual-rpo,
          systems-recovered: systems-recovered,
          systems-failed: systems-failed,
          test-duration: test-duration,
          issues-identified: issues-identified,
          recommendations: recommendations
        }
      )

      ;; Update plan's last tested date
      (map-set continuity-plans
        { plan-id: plan-id }
        (merge plan { last-tested: block-height })
      )
      (ok true)
    )
    ERR-PLAN-NOT-FOUND
  )
)

(define-public (complete-activation
  (activation-id uint)
  (actual-duration uint)
  (effectiveness-score uint))
  (match (map-get? plan-activations { activation-id: activation-id })
    activation
    (begin
      (asserts! (is-eq tx-sender (get activated-by activation)) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status activation) "active") ERR-INVALID-INPUT)
      (asserts! (<= effectiveness-score u10) ERR-INVALID-INPUT) ;; Score out of 10

      (map-set plan-activations
        { activation-id: activation-id }
        (merge activation {
          actual-duration: (some actual-duration),
          effectiveness-score: (some effectiveness-score),
          status: "completed"
        })
      )
      (ok true)
    )
    ERR-PLAN-NOT-FOUND
  )
)

(define-public (send-stakeholder-communication
  (activation-id uint)
  (communication-id uint)
  (recipient principal)
  (message-type (string-ascii 50))
  (content (string-ascii 500)))
  (match (map-get? plan-activations { activation-id: activation-id })
    activation
    (begin
      (asserts! (is-eq tx-sender (get activated-by activation)) ERR-NOT-AUTHORIZED)

      (map-set stakeholder-communications
        { activation-id: activation-id, communication-id: communication-id }
        {
          recipient: recipient,
          message-type: message-type,
          content: content,
          sent-at: block-height,
          acknowledged: false,
          acknowledgment-time: none
        }
      )
      (ok true)
    )
    ERR-PLAN-NOT-FOUND
  )
)

(define-public (acknowledge-communication
  (activation-id uint)
  (communication-id uint))
  (match (map-get? stakeholder-communications { activation-id: activation-id, communication-id: communication-id })
    communication
    (begin
      (asserts! (is-eq tx-sender (get recipient communication)) ERR-NOT-AUTHORIZED)

      (map-set stakeholder-communications
        { activation-id: activation-id, communication-id: communication-id }
        (merge communication {
          acknowledged: true,
          acknowledgment-time: (some block-height)
        })
      )
      (ok true)
    )
    ERR-PLAN-NOT-FOUND
  )
)
