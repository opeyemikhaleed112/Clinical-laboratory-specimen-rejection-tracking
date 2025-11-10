;; specimen-rejection-tracker
;; Document rejection reasons, analyze quality patterns, notify providers,
;; coordinate recollection, and implement corrective actions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-already-recollected (err u104))
(define-constant err-not-notified (err u105))

;; Rejection reason codes
(define-constant reason-hemolyzed u1)
(define-constant reason-clotted u2)
(define-constant reason-insufficient-quantity u3)
(define-constant reason-wrong-container u4)
(define-constant reason-mislabeled u5)
(define-constant reason-unlabeled u6)
(define-constant reason-contaminated u7)
(define-constant reason-damaged u8)
(define-constant reason-expired-container u9)
(define-constant reason-temperature-excursion u10)
(define-constant reason-time-exceeded u11)

;; Specimen types
(define-constant specimen-blood u1)
(define-constant specimen-urine u2)
(define-constant specimen-stool u3)
(define-constant specimen-tissue u4)
(define-constant specimen-other u5)

;; Status constants
(define-constant status-rejected u0)
(define-constant status-provider-notified u1)
(define-constant status-recollection-requested u2)
(define-constant status-recollected u3)
(define-constant status-resolved u4)

;; Data Variables
(define-data-var rejection-counter uint u0)
(define-data-var notification-counter uint u0)
(define-data-var corrective-action-counter uint u0)
(define-data-var pattern-analysis-counter uint u0)

;; Data Maps
(define-map specimen-rejections
    uint
    {
        specimen-id: (string-ascii 100),
        patient-hash: (buff 32),
        specimen-type: uint,
        rejection-reason: uint,
        rejection-date: uint,
        rejecting-technician: principal,
        ordering-provider: principal,
        collection-date: uint,
        received-date: uint,
        detailed-notes: (string-ascii 500),
        photo-hash: (optional (buff 32)),
        status: uint,
        recollection-requested: bool
    }
)

(define-map provider-notifications
    uint
    {
        rejection-id: uint,
        provider: principal,
        notification-date: uint,
        notification-method: (string-ascii 50),
        acknowledged: bool,
        acknowledgment-date: (optional uint),
        urgent: bool
    }
)

(define-map recollection-tracking
    uint
    {
        original-rejection-id: uint,
        request-date: uint,
        requested-by: principal,
        recollection-date: (optional uint),
        new-specimen-id: (optional (string-ascii 100)),
        successful: (optional bool),
        turnaround-time: (optional uint),
        notes: (optional (string-ascii 300))
    }
)

(define-map corrective-actions
    uint
    {
        rejection-pattern-id: uint,
        action-type: (string-ascii 100),
        description: (string-ascii 500),
        implementation-date: uint,
        implemented-by: principal,
        target-completion: uint,
        completed: bool,
        completion-date: (optional uint),
        effectiveness-notes: (optional (string-ascii 300))
    }
)

(define-map quality-patterns
    uint
    {
        pattern-type: (string-ascii 100),
        rejection-reason: uint,
        provider: (optional principal),
        specimen-type: (optional uint),
        occurrences: uint,
        analysis-date: uint,
        analyzed-by: principal,
        severity-score: uint,
        recommendations: (string-ascii 500)
    }
)

(define-map laboratory-staff
    principal
    {
        name: (string-ascii 100),
        role: (string-ascii 50),
        department: (string-ascii 100),
        authorized: bool,
        rejections-processed: uint
    }
)

(define-map healthcare-providers
    principal
    {
        provider-name: (string-ascii 100),
        facility: (string-ascii 100),
        specialty: (string-ascii 100),
        active: bool,
        total-specimens: uint,
        total-rejections: uint
    }
)

(define-map rejection-metrics
    { provider: principal, period: uint }
    {
        specimens-submitted: uint,
        specimens-rejected: uint,
        rejection-rate: uint,
        most-common-reason: uint,
        improvement-trend: bool
    }
)

;; Authorization Functions
(define-private (is-contract-owner)
    (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-staff)
    (match (map-get? laboratory-staff tx-sender)
        staff (get authorized staff)
        false
    )
)

(define-private (is-healthcare-provider)
    (match (map-get? healthcare-providers tx-sender)
        provider (get active provider)
        false
    )
)

;; Public Functions

;; Register laboratory staff
(define-public (register-lab-staff (staff-address principal)
                                   (name (string-ascii 100))
                                   (role (string-ascii 50))
                                   (department (string-ascii 100)))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (map-set laboratory-staff staff-address
            {
                name: name,
                role: role,
                department: department,
                authorized: true,
                rejections-processed: u0
            }
        )
        (ok true)
    )
)

;; Register healthcare provider
(define-public (register-provider (provider-address principal)
                                 (provider-name (string-ascii 100))
                                 (facility (string-ascii 100))
                                 (specialty (string-ascii 100)))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (map-set healthcare-providers provider-address
            {
                provider-name: provider-name,
                facility: facility,
                specialty: specialty,
                active: true,
                total-specimens: u0,
                total-rejections: u0
            }
        )
        (ok true)
    )
)

;; Document specimen rejection
(define-public (document-rejection (specimen-id (string-ascii 100))
                                  (patient-hash (buff 32))
                                  (specimen-type uint)
                                  (rejection-reason uint)
                                  (ordering-provider principal)
                                  (collection-date uint)
                                  (received-date uint)
                                  (detailed-notes (string-ascii 500))
                                  (photo-hash (optional (buff 32))))
    (let
        (
            (rejection-id (+ (var-get rejection-counter) u1))
            (provider (unwrap! (map-get? healthcare-providers ordering-provider) err-not-found))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (asserts! (<= rejection-reason reason-time-exceeded) err-invalid-data)
        (asserts! (<= specimen-type specimen-other) err-invalid-data)
        (map-set specimen-rejections rejection-id
            {
                specimen-id: specimen-id,
                patient-hash: patient-hash,
                specimen-type: specimen-type,
                rejection-reason: rejection-reason,
                rejection-date: stacks-block-height,
                rejecting-technician: tx-sender,
                ordering-provider: ordering-provider,
                collection-date: collection-date,
                received-date: received-date,
                detailed-notes: detailed-notes,
                photo-hash: photo-hash,
                status: status-rejected,
                recollection-requested: false
            }
        )
        (map-set healthcare-providers ordering-provider
            (merge provider {
                total-rejections: (+ (get total-rejections provider) u1)
            })
        )
        (let ((staff (unwrap! (map-get? laboratory-staff tx-sender) err-not-found)))
            (map-set laboratory-staff tx-sender
                (merge staff {
                    rejections-processed: (+ (get rejections-processed staff) u1)
                })
            )
        )
        (var-set rejection-counter rejection-id)
        (ok rejection-id)
    )
)

;; Notify provider about rejection
(define-public (notify-provider (rejection-id uint)
                               (notification-method (string-ascii 50))
                               (urgent bool))
    (let
        (
            (rejection (unwrap! (map-get? specimen-rejections rejection-id) err-not-found))
            (notification-id (+ (var-get notification-counter) u1))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set provider-notifications notification-id
            {
                rejection-id: rejection-id,
                provider: (get ordering-provider rejection),
                notification-date: stacks-block-height,
                notification-method: notification-method,
                acknowledged: false,
                acknowledgment-date: none,
                urgent: urgent
            }
        )
        (map-set specimen-rejections rejection-id
            (merge rejection { status: status-provider-notified })
        )
        (var-set notification-counter notification-id)
        (ok notification-id)
    )
)

;; Acknowledge notification (provider action)
(define-public (acknowledge-notification (notification-id uint))
    (let
        (
            (notification (unwrap! (map-get? provider-notifications notification-id) err-not-found))
        )
        (asserts! (is-healthcare-provider) err-unauthorized)
        (asserts! (is-eq (get provider notification) tx-sender) err-unauthorized)
        (map-set provider-notifications notification-id
            (merge notification {
                acknowledged: true,
                acknowledgment-date: (some stacks-block-height)
            })
        )
        (ok true)
    )
)

;; Request recollection
(define-public (request-recollection (rejection-id uint))
    (let
        (
            (rejection (unwrap! (map-get? specimen-rejections rejection-id) err-not-found))
            (recollection-id (+ (var-get rejection-counter) u1))
        )
        (asserts! (or (is-authorized-staff) (is-healthcare-provider)) err-unauthorized)
        (asserts! (not (get recollection-requested rejection)) err-already-recollected)
        (map-set recollection-tracking recollection-id
            {
                original-rejection-id: rejection-id,
                request-date: stacks-block-height,
                requested-by: tx-sender,
                recollection-date: none,
                new-specimen-id: none,
                successful: none,
                turnaround-time: none,
                notes: none
            }
        )
        (map-set specimen-rejections rejection-id
            (merge rejection {
                status: status-recollection-requested,
                recollection-requested: true
            })
        )
        (ok recollection-id)
    )
)

;; Complete recollection
(define-public (complete-recollection (recollection-id uint)
                                     (new-specimen-id (string-ascii 100))
                                     (successful bool)
                                     (notes (string-ascii 300)))
    (let
        (
            (recollection (unwrap! (map-get? recollection-tracking recollection-id) err-not-found))
            (rejection (unwrap! (map-get? specimen-rejections (get original-rejection-id recollection)) err-not-found))
            (turnaround (- stacks-block-height (get request-date recollection)))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set recollection-tracking recollection-id
            (merge recollection {
                recollection-date: (some stacks-block-height),
                new-specimen-id: (some new-specimen-id),
                successful: (some successful),
                turnaround-time: (some turnaround),
                notes: (some notes)
            })
        )
        (if successful
            (map-set specimen-rejections (get original-rejection-id recollection)
                (merge rejection { status: status-recollected })
            )
            true
        )
        (ok true)
    )
)

;; Analyze quality patterns
(define-public (analyze-pattern (pattern-type (string-ascii 100))
                               (rejection-reason uint)
                               (provider (optional principal))
                               (specimen-type (optional uint))
                               (occurrences uint)
                               (severity-score uint)
                               (recommendations (string-ascii 500)))
    (let
        (
            (pattern-id (+ (var-get pattern-analysis-counter) u1))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (asserts! (<= severity-score u10) err-invalid-data)
        (map-set quality-patterns pattern-id
            {
                pattern-type: pattern-type,
                rejection-reason: rejection-reason,
                provider: provider,
                specimen-type: specimen-type,
                occurrences: occurrences,
                analysis-date: stacks-block-height,
                analyzed-by: tx-sender,
                severity-score: severity-score,
                recommendations: recommendations
            }
        )
        (var-set pattern-analysis-counter pattern-id)
        (ok pattern-id)
    )
)

;; Implement corrective action
(define-public (implement-corrective-action (pattern-id uint)
                                           (action-type (string-ascii 100))
                                           (description (string-ascii 500))
                                           (target-completion uint))
    (let
        (
            (action-id (+ (var-get corrective-action-counter) u1))
            (pattern (unwrap! (map-get? quality-patterns pattern-id) err-not-found))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set corrective-actions action-id
            {
                rejection-pattern-id: pattern-id,
                action-type: action-type,
                description: description,
                implementation-date: stacks-block-height,
                implemented-by: tx-sender,
                target-completion: target-completion,
                completed: false,
                completion-date: none,
                effectiveness-notes: none
            }
        )
        (var-set corrective-action-counter action-id)
        (ok action-id)
    )
)

;; Complete corrective action
(define-public (complete-corrective-action (action-id uint)
                                          (effectiveness-notes (string-ascii 300)))
    (let
        (
            (action (unwrap! (map-get? corrective-actions action-id) err-not-found))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set corrective-actions action-id
            (merge action {
                completed: true,
                completion-date: (some stacks-block-height),
                effectiveness-notes: (some effectiveness-notes)
            })
        )
        (ok true)
    )
)

;; Update provider metrics
(define-public (update-provider-metrics (provider principal)
                                       (period uint)
                                       (specimens-submitted uint)
                                       (specimens-rejected uint)
                                       (most-common-reason uint)
                                       (improvement-trend bool))
    (let
        (
            (rejection-rate (if (> specimens-submitted u0)
                (/ (* specimens-rejected u100) specimens-submitted)
                u0
            ))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set rejection-metrics { provider: provider, period: period }
            {
                specimens-submitted: specimens-submitted,
                specimens-rejected: specimens-rejected,
                rejection-rate: rejection-rate,
                most-common-reason: most-common-reason,
                improvement-trend: improvement-trend
            }
        )
        (ok true)
    )
)

;; Close rejection case
(define-public (close-rejection (rejection-id uint))
    (let
        (
            (rejection (unwrap! (map-get? specimen-rejections rejection-id) err-not-found))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set specimen-rejections rejection-id
            (merge rejection { status: status-resolved })
        )
        (ok true)
    )
)

;; Read-only Functions

(define-read-only (get-rejection (rejection-id uint))
    (ok (map-get? specimen-rejections rejection-id))
)

(define-read-only (get-notification (notification-id uint))
    (ok (map-get? provider-notifications notification-id))
)

(define-read-only (get-recollection (recollection-id uint))
    (ok (map-get? recollection-tracking recollection-id))
)

(define-read-only (get-corrective-action (action-id uint))
    (ok (map-get? corrective-actions action-id))
)

(define-read-only (get-quality-pattern (pattern-id uint))
    (ok (map-get? quality-patterns pattern-id))
)

(define-read-only (get-staff-info (staff-address principal))
    (ok (map-get? laboratory-staff staff-address))
)

(define-read-only (get-provider-info (provider-address principal))
    (ok (map-get? healthcare-providers provider-address))
)

(define-read-only (get-provider-metrics (provider principal) (period uint))
    (ok (map-get? rejection-metrics { provider: provider, period: period }))
)

(define-read-only (get-rejection-counter)
    (ok (var-get rejection-counter))
)

(define-read-only (get-notification-counter)
    (ok (var-get notification-counter))
)

(define-read-only (get-corrective-action-counter)
    (ok (var-get corrective-action-counter))
)

(define-read-only (get-pattern-analysis-counter)
    (ok (var-get pattern-analysis-counter))
)

(define-read-only (get-contract-owner)
    (ok contract-owner)
)
