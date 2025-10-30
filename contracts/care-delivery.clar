;; care-delivery.clar
;; Self-contained visit lifecycle, SOAP notes, prescriptions, labs, and reminders.
;; No traits and no cross-contract calls.

;; ===============
;; Errors
(define-constant ERR-NOT-OWNER u200)
(define-constant ERR-NOT-ADMIN u201)
(define-constant ERR-NOT-CLINICIAN u202)
(define-constant ERR-NOT-PATIENT u203)
(define-constant ERR-BAD-STATE u204)
(define-constant ERR-NOT-FOUND u205)

;; Visit status enum
(define-constant VS-REQUESTED u0)
(define-constant VS-CONFIRMED u1)
(define-constant VS-COMPLETED u2)
(define-constant VS-CANCELED u3)

;; Priority enum for labs
(define-constant PRI-ROUTINE u0)
(define-constant PRI-URGENT u1)

;; ===============
(define-data-var owner principal tx-sender)
(define-map admins principal bool)
(define-map clinicians principal bool)

(define-read-only (is-owner (who principal)) (is-eq who (var-get owner)))
(define-read-only (is-admin (who principal)) (or (is-eq who (var-get owner)) (default-to false (map-get? admins who))))
(define-read-only (is-clinician (who principal)) (default-to false (map-get? clinicians who)))

(define-private (assert-owner) (if (is-owner tx-sender) (ok true) (err ERR-NOT-OWNER)))
(define-private (assert-admin) (if (is-admin tx-sender) (ok true) (err ERR-NOT-ADMIN)))
(define-private (assert-clinician) (if (is-clinician tx-sender) (ok true) (err ERR-NOT-CLINICIAN)))

(define-public (add-admin (who principal)) (begin (try! (assert-owner)) (map-set admins who true) (print {event: "add-admin", who: who}) (ok true)))
(define-public (remove-admin (who principal)) (begin (try! (assert-owner)) (map-delete admins who) (print {event: "remove-admin", who: who}) (ok true)))
(define-public (add-clinician (who principal)) (begin (try! (assert-admin)) (map-set clinicians who true) (print {event: "add-clinician", who: who}) (ok true)))
(define-public (remove-clinician (who principal)) (begin (try! (assert-admin)) (map-delete clinicians who) (print {event: "remove-clinician", who: who}) (ok true)))

;; ===============
;; Visits
(define-data-var next-visit-id uint u1)
(define-map visits
  uint
  {
    patient: principal,
    status: uint,
    scheduled: uint,                 ;; block height target
    reason: (string-ascii 200),
    created-at: uint,
    updated-at: uint
  })

(define-public (request-visit (scheduled uint) (reason (string-ascii 200)))
(let ((id (var-get next-visit-id)) (now u0))
    (map-set visits id {
      patient: tx-sender,
      status: VS-REQUESTED,
      scheduled: scheduled,
      reason: reason,
      created-at: now,
      updated-at: now
    })
    (var-set next-visit-id (+ id u1))
    (print {event: "visit-request", id: id, patient: tx-sender, scheduled: scheduled})
    (ok id)))

(define-read-only (get-visit (id uint))
  (match (map-get? visits id) v (ok v) (err ERR-NOT-FOUND)))

(define-private (visit-of (id uint))
  (match (map-get? visits id) v (ok v) (err ERR-NOT-FOUND)))

(define-public (confirm-visit (id uint))
  (let ((v (try! (visit-of id))) (now u0))
    (try! (assert-clinician))
    (if (is-eq (get status v) VS-REQUESTED)
        (begin
          (map-set visits id (merge v {status: VS-CONFIRMED, updated-at: now}))
          (print {event: "visit-confirm", id: id, by: tx-sender})
          (ok true))
        (err ERR-BAD-STATE))))

(define-public (complete-visit (id uint))
  (let ((v (try! (visit-of id))) (now u0))
    (try! (assert-clinician))
    (if (or (is-eq (get status v) VS-CONFIRMED)
            (is-eq (get status v) VS-REQUESTED))
        (begin
          (map-set visits id (merge v {status: VS-COMPLETED, updated-at: now}))
          (print {event: "visit-complete", id: id, by: tx-sender})
          (ok true))
        (err ERR-BAD-STATE))))

(define-public (cancel-visit (id uint))
  (let ((v (try! (visit-of id))) (now u0))
    (if (is-eq (get patient v) tx-sender)
        (if (or (is-eq (get status v) VS-REQUESTED)
                (is-eq (get status v) VS-CONFIRMED))
            (begin
              (map-set visits id (merge v {status: VS-CANCELED, updated-at: now}))
              (print {event: "visit-cancel", id: id, by: tx-sender})
              (ok true))
            (err ERR-BAD-STATE))
        (err ERR-NOT-PATIENT))))

;; ===============
;; SOAP notes per visit (clinician only)
(define-map soap
  uint
  {
    s: (string-ascii 280),
    o: (string-ascii 280),
    a: (string-ascii 280),
    p: (string-ascii 280),
    author: principal,
    created-at: uint
  })

(define-public (write-soap (id uint) (s (string-ascii 280)) (o (string-ascii 280)) (a (string-ascii 280)) (p (string-ascii 280)))
  (let ((v (try! (visit-of id))) (now u0))
    (try! (assert-clinician))
    (if (or (is-eq (get status v) VS-CONFIRMED)
            (is-eq (get status v) VS-COMPLETED))
        (begin
          (map-set soap id {s: s, o: o, a: a, p: p, author: tx-sender, created-at: now})
          (print {event: "soap-write", id: id, by: tx-sender})
          (ok true))
        (err ERR-BAD-STATE))))

(define-read-only (get-soap (id uint))
  (match (map-get? soap id) r (ok r) (err ERR-NOT-FOUND)))

;; ===============
;; eRx
(define-data-var next-rx-id uint u1)
(define-map rx
  uint
  {
    visit: uint,
    patient: principal,
    prescriber: principal,
    drug: (string-ascii 64),
    dose: (string-ascii 64),
    qty: uint,
    refills: uint,
    sig: (string-ascii 160),
    created-at: uint
  })

(define-public (prescribe (visit uint) (drug (string-ascii 64)) (dose (string-ascii 64)) (qty uint) (refills uint) (sig (string-ascii 160)))
  (let ((v (try! (visit-of visit))) (id (var-get next-rx-id)) (now u0))
    (try! (assert-clinician))
    (if (or (is-eq (get status v) VS-CONFIRMED)
            (is-eq (get status v) VS-COMPLETED))
        (begin
          (map-set rx id {
            visit: visit,
            patient: (get patient v),
            prescriber: tx-sender,
            drug: drug,
            dose: dose,
            qty: qty,
            refills: refills,
            sig: sig,
            created-at: now
          })
          (var-set next-rx-id (+ id u1))
          (print {event: "rx", id: id, visit: visit})
          (ok id))
        (err ERR-BAD-STATE))))

(define-read-only (get-rx (id uint)) (match (map-get? rx id) r (ok r) (err ERR-NOT-FOUND)))

;; ===============
;; Labs
(define-data-var next-lab-id uint u1)
(define-map labs
  uint
  {
    visit: uint,
    patient: principal,
    clinician: principal,
    code: (string-ascii 32),
    priority: uint,
    status: uint,                     ;; 0 ordered, 1 resulted, 2 canceled
    note: (optional (string-ascii 160)),
    created-at: uint,
    updated-at: uint
  })

(define-public (order-lab (visit uint) (code (string-ascii 32)) (priority uint) (note (optional (string-ascii 160))))
  (let ((v (try! (visit-of visit))) (id (var-get next-lab-id)) (now u0))
    (try! (assert-clinician))
    (if (or (is-eq priority PRI-ROUTINE) (is-eq priority PRI-URGENT))
        (begin
          (map-set labs id {
            visit: visit,
            patient: (get patient v),
            clinician: tx-sender,
            code: code,
            priority: priority,
            status: u0,
            note: note,
            created-at: now,
            updated-at: now
          })
          (var-set next-lab-id (+ id u1))
          (print {event: "lab-order", id: id, visit: visit})
          (ok id))
        (err ERR-BAD-STATE))))

(define-public (set-lab-status (id uint) (status uint) (note (optional (string-ascii 160))))
  (let ((now u0))
    (try! (assert-clinician))
    (match (map-get? labs id)
      lab
      (begin
        (map-set labs id (merge lab {status: status, note: note, updated-at: now}))
        (print {event: "lab-status", id: id, status: status})
        (ok true))
      (err ERR-NOT-FOUND))))

(define-read-only (get-lab (id uint)) (match (map-get? labs id) r (ok r) (err ERR-NOT-FOUND)))

;; ===============
;; Reminders
(define-data-var next-rem-id uint u1)
(define-map reminders
  uint
  {
    patient: principal,
    message: (string-ascii 160),
    due: uint,
    created-by: principal,
    created-at: uint
  })

(define-public (add-reminder (patient principal) (message (string-ascii 160)) (due uint))
(let ((id (var-get next-rem-id)) (now u0))
    (try! (assert-clinician))
    (map-set reminders id {patient: patient, message: message, due: due, created-by: tx-sender, created-at: now})
    (var-set next-rem-id (+ id u1))
    (print {event: "reminder", id: id, patient: patient})
    (ok id)))

(define-read-only (get-reminder (id uint)) (match (map-get? reminders id) r (ok r) (err ERR-NOT-FOUND)))

;; ===============
;; Owner transfer
(define-public (transfer-ownership (to principal))
  (begin (try! (assert-owner)) (var-set owner to) (print {event: "transfer-owner", to: to}) (ok true)))
