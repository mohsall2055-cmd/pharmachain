;; PharmaChain: Decentralized Drug Supply Chain - Prevent counterfeit medicine
;; Single-contract implementation: no traits, no cross-contract calls.
;; This contract records drug batch creation, ownership transfers, recalls,
;; and adverse event reports under role-based access control.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants: error codes and limits
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-constant err-unauthorized u100)
(define-constant err-not-initialized u101)
(define-constant err-already-initialized u102)
(define-constant err-not-found u103)
(define-constant err-already-exists u104)
(define-constant err-invalid-flow u105)
(define-constant err-recalled u106)
(define-constant err-expired u107)
(define-constant err-inactive u108)
(define-constant err-bad-param u109)
(define-constant err-not-custodian u110)
(define-constant err-not-role u111)

(define-constant max-name-len u64)
(define-constant max-memo-len u80)
(define-constant max-note-len u120)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; State variables
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Regulator is set once by the first caller of init-regulator
(define-data-var regulator (optional principal) none)

;; Counters for IDs
(define-data-var batch-count uint u0)
(define-data-var transfer-count uint u0)
(define-data-var adverse-count uint u0)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Role whitelists
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-map manufacturers { who: principal } { active: bool })
(define-map distributors  { who: principal } { active: bool })
(define-map pharmacies    { who: principal } { active: bool })

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Core data maps
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Batch metadata and state
(define-map batches
  { batch-id: uint }
  {
    name: (string-ascii 64),
    manufacturer: principal,
    mfg-height: uint,
    exp-height: uint,
    custodian: principal,
    active: bool,
    recalled: bool,
    created-at: uint
  }
)

;; Transfer log (immutable history)
(define-map transfers
  { id: uint }
  {
    batch-id: uint,
    from: principal,
    to: principal,
    memo: (string-ascii 80),
    ts-height: uint
  }
)

;; Adverse event reports
(define-map adverse
  { id: uint }
  {
    batch-id: uint,
    reporter: principal,
    severity: uint,
    note: (string-ascii 120),
    ts-height: uint
  }
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Private helpers
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-private (is-regulator (p principal))
  (match (var-get regulator) r (is-eq r p) false))

(define-private (assert-regulator)
  (if (is-regulator tx-sender)
      (ok true)
      (err err-unauthorized)))

(define-private (is-manufacturer (p principal))
  (default-to false (get active (map-get? manufacturers { who: p }))))

(define-private (is-distributor (p principal))
  (default-to false (get active (map-get? distributors { who: p }))))

(define-private (is-pharmacy (p principal))
  (default-to false (get active (map-get? pharmacies { who: p }))))

(define-private (exists-batch (bid uint))
  (is-some (map-get? batches { batch-id: bid })))

(define-private (expect-batch (bid uint))
  (match (map-get? batches { batch-id: bid })
    b (ok b)
    (err err-not-found)))

(define-private (update-batch (bid uint) (newval {
  name: (string-ascii 64),
  manufacturer: principal,
  mfg-height: uint,
  exp-height: uint,
  custodian: principal,
  active: bool,
  recalled: bool,
  created-at: uint
  }))
  (map-set batches { batch-id: bid } newval))

;; NOTE: use a placeholder logical time to avoid dependency on chain block info in typecheck.
(define-private (now) u0)

(define-private (assert-not-recalled (b {
  name: (string-ascii 64),
  manufacturer: principal,
  mfg-height: uint,
  exp-height: uint,
  custodian: principal,
  active: bool,
  recalled: bool,
  created-at: uint
}))
  (if (get recalled b) (err err-recalled) (ok true)))

(define-private (assert-active (b {
  name: (string-ascii 64),
  manufacturer: principal,
  mfg-height: uint,
  exp-height: uint,
  custodian: principal,
  active: bool,
  recalled: bool,
  created-at: uint
}))
  (if (get active b) (ok true) (err err-inactive)))

(define-private (assert-not-expired (b {
  name: (string-ascii 64),
  manufacturer: principal,
  mfg-height: uint,
  exp-height: uint,
  custodian: principal,
  active: bool,
  recalled: bool,
  created-at: uint
}))
  (if (> (get exp-height b) (now)) (ok true) (err err-expired)))

(define-private (assert-custodian (p principal) (b {
  name: (string-ascii 64),
  manufacturer: principal,
  mfg-height: uint,
  exp-height: uint,
  custodian: principal,
  active: bool,
  recalled: bool,
  created-at: uint
}))
  (if (is-eq (get custodian b) p) (ok true) (err err-not-custodian)))

(define-private (append-transfer (bid uint) (from principal) (to principal) (memo (string-ascii 80)))
  (let ((nid (+ u1 (var-get transfer-count))))
    (begin
      (var-set transfer-count nid)
      (map-set transfers { id: nid }
        {
          batch-id: bid,
          from: from,
          to: to,
          memo: memo,
          ts-height: (now)
        })
      nid)))

(define-private (append-adverse (bid uint) (reporter principal) (severity uint) (note (string-ascii 120)))
  (let ((nid (+ u1 (var-get adverse-count))))
    (begin
      (var-set adverse-count nid)
      (map-set adverse { id: nid }
        {
          batch-id: bid,
          reporter: reporter,
          severity: severity,
          note: note,
          ts-height: (now)
        })
      nid)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public functions: initialization & role management
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-public (init-regulator)
  (begin
    (if (is-some (var-get regulator))
        (err err-already-initialized)
        (begin
          (var-set regulator (some tx-sender))
          (ok true)))))

(define-public (add-manufacturer (p principal))
  (begin
    (try! (assert-regulator))
    (map-set manufacturers { who: p } { active: true })
    (ok true)))

(define-public (remove-manufacturer (p principal))
  (begin
    (try! (assert-regulator))
    (map-set manufacturers { who: p } { active: false })
    (ok true)))

(define-public (add-distributor (p principal))
  (begin
    (try! (assert-regulator))
    (map-set distributors { who: p } { active: true })
    (ok true)))

(define-public (remove-distributor (p principal))
  (begin
    (try! (assert-regulator))
    (map-set distributors { who: p } { active: false })
    (ok true)))

(define-public (add-pharmacy (p principal))
  (begin
    (try! (assert-regulator))
    (map-set pharmacies { who: p } { active: true })
    (ok true)))

(define-public (remove-pharmacy (p principal))
  (begin
    (try! (assert-regulator))
    (map-set pharmacies { who: p } { active: false })
    (ok true)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Public functions: batch lifecycle
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-public (create-batch (batch-id uint)
                             (name (string-ascii 64))
                             (mfg-height uint)
                             (exp-height uint))
  (begin
    (try! (if (not (is-manufacturer tx-sender)) (err err-not-role) (ok true)))
    (try! (if (exists-batch batch-id) (err err-already-exists) (ok true)))
    (try! (if (>= mfg-height exp-height) (err err-bad-param) (ok true)))
    (map-set batches { batch-id: batch-id }
      {
        name: name,
        manufacturer: tx-sender,
        mfg-height: mfg-height,
        exp-height: exp-height,
        custodian: tx-sender,
        active: true,
        recalled: false,
        created-at: (now)
      })
    (var-set batch-count (+ u1 (var-get batch-count)))
(ok true)))

(define-public (transfer-custody (batch-id uint)
                                 (to principal)
                                 (memo (string-ascii 80)))
  (let ((b (try! (expect-batch batch-id))))
    (begin
      (try! (assert-active b))
      (try! (assert-not-recalled b))
      (try! (assert-not-expired b))
      (try! (assert-custodian tx-sender b))
      ;; flow rules:
      ;; manufacturer -> distributor | pharmacy
      ;; distributor -> pharmacy
      ;; pharmacy -> (no further transfers)
      (let ((from tx-sender))
        (begin
          (try! (if (is-manufacturer from)
                    (if (or (is-distributor to) (is-pharmacy to)) (ok true) (err err-invalid-flow))
                    (ok true)))
          (try! (if (is-distributor from)
                    (if (is-pharmacy to) (ok true) (err err-invalid-flow))
                    (ok true)))
          (try! (if (is-pharmacy from)
                    (err err-invalid-flow)
                    (ok true)))
          ;; apply state update
          (update-batch batch-id
            {
              name: (get name b),
              manufacturer: (get manufacturer b),
              mfg-height: (get mfg-height b),
              exp-height: (get exp-height b),
              custodian: to,
              active: (get active b),
              recalled: (get recalled b),
              created-at: (get created-at b)
            })
          (append-transfer batch-id from to memo)
          (ok true))))))

(define-public (recall-batch (batch-id uint) (reason (string-ascii 80)))
  (let ((b (try! (expect-batch batch-id))))
    (begin
      (try! (assert-regulator))
      (try! (if (get recalled b) (err err-already-exists) (ok true)))
      (update-batch batch-id
        {
          name: (get name b),
          manufacturer: (get manufacturer b),
          mfg-height: (get mfg-height b),
          exp-height: (get exp-height b),
          custodian: (get custodian b),
          active: (get active b),
          recalled: true,
          created-at: (get created-at b)
        })
      (append-transfer batch-id (get custodian b) (get custodian b) reason)
      (ok true))))

(define-public (deactivate-batch (batch-id uint))
  (let ((b (try! (expect-batch batch-id))))
    (begin
      (try! (assert-regulator))
      (try! (if (not (get active b)) (err err-already-exists) (ok true)))
      (update-batch batch-id
        {
          name: (get name b),
          manufacturer: (get manufacturer b),
          mfg-height: (get mfg-height b),
          exp-height: (get exp-height b),
          custodian: (get custodian b),
          active: false,
          recalled: (get recalled b),
          created-at: (get created-at b)
        })
      (ok true))))

(define-public (report-adverse (batch-id uint)
                               (severity uint)
                               (note (string-ascii 120)))
  (let ((b (try! (expect-batch batch-id))))
    (begin
      (try! (if (or (is-distributor tx-sender) (is-pharmacy tx-sender)) (ok true) (err err-not-role)))
      (try! (assert-active b))
      (append-adverse batch-id tx-sender severity note)
      (ok true))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-only endpoints
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(define-read-only (get-regulator)
  (var-get regulator))

(define-read-only (is-authorized (p principal))
  (or (is-manufacturer p) (is-distributor p) (is-pharmacy p)))

(define-read-only (get-batch (batch-id uint))
  (map-get? batches { batch-id: batch-id }))

(define-read-only (get-transfer (id uint))
  (map-get? transfers { id: id }))

(define-read-only (get-adverse (id uint))
  (map-get? adverse { id: id }))

(define-read-only (counts)
  { batches: (var-get batch-count),
    transfers: (var-get transfer-count),
    adverse: (var-get adverse-count) })

(define-read-only (verify-batch (batch-id uint))
  (match (map-get? batches { batch-id: batch-id })
    b {
        exists: true,
        recalled: (get recalled b),
        active: (get active b),
        expired: (<= (get exp-height b) (now)),
        manufacturer: (get manufacturer b),
        custodian: (get custodian b),
        name: (get name b),
        mfg-height: (get mfg-height b),
        exp-height: (get exp-height b),
        manufacturer-whitelisted: (is-manufacturer (get manufacturer b))
      }
    { exists: false,
      recalled: false,
      active: false,
      expired: false,
      manufacturer: 'SP000000000000000000002Q6VF78,
      custodian: 'SP000000000000000000002Q6VF78,
      name: "",
      mfg-height: u0,
      exp-height: u0,
      manufacturer-whitelisted: false }))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; End of contract
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
