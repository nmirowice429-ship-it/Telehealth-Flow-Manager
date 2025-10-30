;; patient-journey.clar
;; Self-contained patient intake, consent, insurance, and triage routing.
;; No traits and no cross-contract calls.

;; ===============
;; Errors
;; ===============
(define-constant ERR-NOT-OWNER u100)
(define-constant ERR-NOT-ADMIN u101)
(define-constant ERR-NOT-CLINICIAN u102)
(define-constant ERR-INVALID-TRIAGE u103)
(define-constant ERR-NO-RECORD u104)

;; ===============
(define-data-var owner principal tx-sender)

;; Admins and clinicians
(define-map admins principal bool)
(define-map clinicians principal bool)

;; ===============
;; Triage categories
(define-constant TRIAGE-UNKNOWN u0)
(define-constant TRIAGE-ROUTINE u1)
(define-constant TRIAGE-URGENT u2)
(define-constant TRIAGE-EMERGENCY u3)

(define-read-only (is-valid-triage (cat uint))
  (or (is-eq cat TRIAGE-UNKNOWN)
      (is-eq cat TRIAGE-ROUTINE)
      (is-eq cat TRIAGE-URGENT)
      (is-eq cat TRIAGE-EMERGENCY)))

;; ===============
;; Patient records

;; Intake form per patient
;; Types kept compact and ASCII-only for portability.
(define-map intake
  principal
  {
    name: (string-ascii 64),
    dob: uint,                       ;; YYYYMMDD
    complaint: (string-ascii 200),
    notes: (optional (string-ascii 280)),
    vitals: (optional {
      hr: uint,                      ;; heart rate bpm
      sys: uint,                     ;; systolic
      dia: uint                      ;; diastolic
    }),
    updated-at: uint
  })

;; Consent flags
(define-map consent
  principal
  {
    care: bool,
    privacy: bool,
    revoked: bool,
    updated-at: uint
  })

;; Insurance record
(define-map insurance
  principal
  {
    payer: uint,                     ;; payer code
    member: (string-ascii 48),
    policy: (string-ascii 48),
    group: (optional (string-ascii 48)),
    exp: uint,                       ;; YYYYMMDD
    updated-at: uint
  })

;; Triage label and who set it
(define-map triage
  principal
  {
    category: uint,
    set-by: principal,
    updated-at: uint
  })

;; ===============
;; Helpers
(define-read-only (is-owner (who principal)) (is-eq who (var-get owner)))
(define-read-only (is-admin (who principal))
  (or (is-eq who (var-get owner))
      (default-to false (map-get? admins who))))
(define-read-only (is-clinician (who principal))
  (default-to false (map-get? clinicians who)))

(define-private (assert-owner)
  (if (is-owner tx-sender)
      (ok true)
      (err ERR-NOT-OWNER)))

(define-private (assert-admin)
  (if (is-admin tx-sender)
      (ok true)
      (err ERR-NOT-ADMIN)))

(define-private (assert-clinician)
  (if (is-clinician tx-sender)
      (ok true)
      (err ERR-NOT-CLINICIAN)))

;; ===============
;; Admin/role management
(define-public (add-admin (who principal))
(begin
    (try! (assert-owner))
    (map-set admins who true)
    (print {event: "add-admin", who: who})
    (ok true)))

(define-public (remove-admin (who principal))
(begin
    (try! (assert-owner))
    (map-delete admins who)
    (print {event: "remove-admin", who: who})
    (ok true)))

(define-public (add-clinician (who principal))
(begin
    (try! (assert-admin))
    (map-set clinicians who true)
    (print {event: "add-clinician", who: who})
    (ok true)))

(define-public (remove-clinician (who principal))
(begin
    (try! (assert-admin))
    (map-delete clinicians who)
    (print {event: "remove-clinician", who: who})
    (ok true)))

;; ===============
;; Patient-facing actions
(define-public (submit-intake
  (name (string-ascii 64))
  (dob uint)
  (complaint (string-ascii 200))
  (notes (optional (string-ascii 280)))
  (vitals (optional {hr: uint, sys: uint, dia: uint})))
(let ((now u0))
    (map-set intake tx-sender {
      name: name,
      dob: dob,
      complaint: complaint,
      notes: notes,
      vitals: vitals,
      updated-at: now
    })
    (print {event: "submit-intake", who: tx-sender, at: now})
    (ok true)))

(define-public (set-consent (care bool) (privacy bool))
(let ((now u0))
    (map-set consent tx-sender {
      care: care,
      privacy: privacy,
      revoked: false,
      updated-at: now
    })
    (print {event: "set-consent", who: tx-sender, at: now, care: care, privacy: privacy})
    (ok true)))

(define-public (revoke-consent)
(let ((now u0))
    (map-set consent tx-sender {
      care: false,
      privacy: false,
      revoked: true,
      updated-at: now
    })
    (print {event: "revoke-consent", who: tx-sender, at: now})
    (ok true)))

(define-public (set-insurance
  (payer uint)
  (member (string-ascii 48))
  (policy (string-ascii 48))
  (group (optional (string-ascii 48)))
  (exp uint))
(let ((now u0))
    (map-set insurance tx-sender {
      payer: payer,
      member: member,
      policy: policy,
      group: group,
      exp: exp,
      updated-at: now
    })
    (print {event: "set-insurance", who: tx-sender, at: now, payer: payer})
    (ok true)))

(define-public (self-triage (category uint))
  (if (is-valid-triage category)
      (let ((now u0))
        (map-set triage tx-sender {
          category: category,
          set-by: tx-sender,
          updated-at: now
        })
        (print {event: "self-triage", who: tx-sender, cat: category, at: now})
        (ok true))
      (err ERR-INVALID-TRIAGE)))

;; ===============
;; Clinician actions
(define-public (set-triage-by (patient principal) (category uint))
(begin
    (try! (assert-clinician))
    (if (is-valid-triage category)
        (let ((now u0))
          (map-set triage patient {
            category: category,
            set-by: tx-sender,
            updated-at: now
          })
          (print {event: "triage", patient: patient, cat: category, by: tx-sender, at: now})
          (ok true))
        (err ERR-INVALID-TRIAGE))))

;; ===============
;; Read-only getters
(define-read-only (get-intake (who principal))
  (match (map-get? intake who)
    some-record (ok some-record)
    (err ERR-NO-RECORD)))

(define-read-only (get-consent (who principal))
  (match (map-get? consent who)
    some-record (ok some-record)
    (err ERR-NO-RECORD)))

(define-read-only (get-insurance (who principal))
  (match (map-get? insurance who)
    some-record (ok some-record)
    (err ERR-NO-RECORD)))

(define-read-only (get-triage (who principal))
  (match (map-get? triage who)
    some-record (ok some-record)
    (err ERR-NO-RECORD)))

;; ===============
;; Owner transfer if needed
(define-public (transfer-ownership (to principal))
(begin
    (try! (assert-owner))
    (var-set owner to)
    (print {event: "transfer-owner", to: to})
    (ok true)))
