;; Scholar DAO Smart Contract
;; A decentralized autonomous organization for funding underprivileged students
;; Built on Stacks blockchain using Clarity

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-APPLICATION-NOT-FOUND (err u102))
(define-constant ERR-ALREADY-VOTED (err u103))
(define-constant ERR-INSUFFICIENT-FUNDS (err u104))
(define-constant ERR-VOTING-CLOSED (err u105))
(define-constant ERR-INVALID-STATUS (err u106))
(define-constant ERR-NOT-CONTRIBUTOR (err u107))
(define-constant ERR-APPLICATION-EXISTS (err u108))
(define-constant ERR-INVALID-PARAMETERS (err u109))

;; Minimum contribution required for voting rights (0.1 STX)
(define-constant MIN-CONTRIBUTION-FOR-VOTING u100000)

;; Minimum application amount (0.01 STX)
(define-constant MIN-APPLICATION-AMOUNT u10000)

;; Maximum application amount (10 STX)
(define-constant MAX-APPLICATION-AMOUNT u10000000)

;; Voting period in blocks (approximately 7 days)
(define-constant VOTING-PERIOD-BLOCKS u1008)

;; Application statuses
(define-constant STATUS-PENDING "pending")
(define-constant STATUS-VOTING "voting")
(define-constant STATUS-APPROVED "approved")
(define-constant STATUS-REJECTED "rejected")
(define-constant STATUS-FUNDED "funded")

;; Data Variables
(define-data-var dao-initialized bool false)
(define-data-var total-funds uint u0)
(define-data-var application-counter uint u0)
(define-data-var min-application-amount uint MIN-APPLICATION-AMOUNT)
(define-data-var dao-admin principal CONTRACT-OWNER)

;; Data Maps

;; Contributors map: tracks funding contributions and voting power
(define-map contributors principal {
  total-contributed: uint,
  voting-power: uint,
  last-contribution-block: uint,
  is-active: bool
})

;; Applications map: stores scholarship applications
(define-map applications uint {
  student-address: principal,
  amount-requested: uint,
  description: (string-utf8 500),
  status: (string-ascii 20),
  votes-for: uint,
  votes-against: uint,
  total-voting-power: uint,
  created-at-block: uint,
  voting-deadline: uint,
  funding-distributed: bool
})

;; Votes map: tracks individual votes on applications
(define-map votes { application-id: uint, voter: principal } {
  vote-type: bool, ;; true for approve, false for reject
  voting-power: uint,
  voted-at-block: uint
})

;; Student applications tracking: prevents duplicate applications
(define-map student-applications principal uint)

;; Milestones map: tracks student progress (future feature)
(define-map milestones { application-id: uint, milestone-id: uint } {
  description: (string-utf8 200),
  amount: uint,
  completed: bool,
  verified-by: (optional principal),
  completed-at-block: (optional uint)
})

;; Read-only functions

;; Get total funds available in the DAO
(define-read-only (get-total-funds)
  (var-get total-funds)
)

;; Get contributor information
(define-read-only (get-contributor (contributor principal))
  (map-get? contributors contributor)
)

;; Get application details
(define-read-only (get-application (application-id uint))
  (map-get? applications application-id)
)

;; Get application count
(define-read-only (get-application-count)
  (var-get application-counter)
)

;; Get voting information for a specific voter and application
(define-read-only (get-vote (application-id uint) (voter principal))
  (map-get? votes { application-id: application-id, voter: voter })
)

;; Check if user has voting rights
(define-read-only (has-voting-rights (contributor principal))
  (match (map-get? contributors contributor)
    contributor-data (
      and 
        (get is-active contributor-data)
        (>= (get total-contributed contributor-data) MIN-CONTRIBUTION-FOR-VOTING)
    )
    false
  )
)

;; Get student's active application ID
(define-read-only (get-student-application (student principal))
  (map-get? student-applications student)
)

;; Check if DAO is initialized
(define-read-only (is-dao-initialized)
  (var-get dao-initialized)
)

;; Get current DAO admin
(define-read-only (get-dao-admin)
  (var-get dao-admin)
)

;; Get minimum application amount
(define-read-only (get-min-application-amount)
  (var-get min-application-amount)
)

;; Calculate voting power based on contribution
(define-read-only (calculate-voting-power (contribution uint))
  ;; Simple linear voting power: 1 STX = 1000000 voting power
  contribution
)

;; Public functions

;; Initialize the DAO (can only be called once by contract owner)
(define-public (initialize-dao)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get dao-initialized)) ERR-INVALID-PARAMETERS)
    (var-set dao-initialized true)
    (ok true)
  )
)

;; Contribute funds to the DAO
(define-public (contribute-funds (amount uint))
  (let (
    (current-contributor (default-to 
      { total-contributed: u0, voting-power: u0, last-contribution-block: u0, is-active: true }
      (map-get? contributors tx-sender)
    ))
    (new-total (+ (get total-contributed current-contributor) amount))
    (new-voting-power (calculate-voting-power new-total))
  )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (var-get dao-initialized) ERR-INVALID-PARAMETERS)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update contributor data
    (map-set contributors tx-sender {
      total-contributed: new-total,
      voting-power: new-voting-power,
      last-contribution-block: stacks-block-height,
      is-active: true
    })
    
    ;; Update total funds
    (var-set total-funds (+ (var-get total-funds) amount))
    
    (ok amount)
  )
)

;; Submit scholarship application
(define-public (submit-application (amount-requested uint) (description (string-utf8 500)))
  (let (
    (application-id (+ (var-get application-counter) u1))
    (voting-deadline (+ stacks-block-height VOTING-PERIOD-BLOCKS))
  )
    (asserts! (var-get dao-initialized) ERR-INVALID-PARAMETERS)
    (asserts! (>= amount-requested (var-get min-application-amount)) ERR-INVALID-AMOUNT)
    (asserts! (<= amount-requested MAX-APPLICATION-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (> (len description) u10) ERR-INVALID-PARAMETERS)
    (asserts! (is-none (map-get? student-applications tx-sender)) ERR-APPLICATION-EXISTS)
    
    ;; Create application
    (map-set applications application-id {
      student-address: tx-sender,
      amount-requested: amount-requested,
      description: description,
      status: STATUS-VOTING,
      votes-for: u0,
      votes-against: u0,
      total-voting-power: u0,
      created-at-block: stacks-block-height,
      voting-deadline: voting-deadline,
      funding-distributed: false
    })
    
    ;; Track student's application
    (map-set student-applications tx-sender application-id)
    
    ;; Update counter
    (var-set application-counter application-id)
    
    (ok application-id)
  )
)

;; Vote on an application
(define-public (vote-on-application (application-id uint) (approve bool))
  (let (
    (application (unwrap! (map-get? applications application-id) ERR-APPLICATION-NOT-FOUND))
    (contributor (unwrap! (map-get? contributors tx-sender) ERR-NOT-CONTRIBUTOR))
    (voter-power (get voting-power contributor))
  )
    (asserts! (var-get dao-initialized) ERR-INVALID-PARAMETERS)
    (asserts! (has-voting-rights tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status application) STATUS-VOTING) ERR-VOTING-CLOSED)
    (asserts! (<= stacks-block-height (get voting-deadline application)) ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? votes { application-id: application-id, voter: tx-sender })) ERR-ALREADY-VOTED)
    
    ;; Record vote
    (map-set votes { application-id: application-id, voter: tx-sender } {
      vote-type: approve,
      voting-power: voter-power,
      voted-at-block: stacks-block-height
    })
    
    ;; Update application vote counts
    (if approve
      (map-set applications application-id (merge application {
        votes-for: (+ (get votes-for application) voter-power),
        total-voting-power: (+ (get total-voting-power application) voter-power)
      }))
      (map-set applications application-id (merge application {
        votes-against: (+ (get votes-against application) voter-power),
        total-voting-power: (+ (get total-voting-power application) voter-power)
      }))
    )
    
    (ok true)
  )
)

;; Finalize voting for an application
(define-public (finalize-voting (application-id uint))
  (let (
    (application (unwrap! (map-get? applications application-id) ERR-APPLICATION-NOT-FOUND))
    (votes-for (get votes-for application))
    (votes-against (get votes-against application))
    (total-votes (get total-voting-power application))
  )
    (asserts! (var-get dao-initialized) ERR-INVALID-PARAMETERS)
    (asserts! (is-eq (get status application) STATUS-VOTING) ERR-INVALID-STATUS)
    (asserts! (> stacks-block-height (get voting-deadline application)) ERR-VOTING-CLOSED)
    
    ;; Determine result - simple majority with minimum participation
    (let (
      (approved (and (> total-votes u0) (> votes-for votes-against)))
      (new-status (if approved STATUS-APPROVED STATUS-REJECTED))
    )
      ;; Update application status
      (map-set applications application-id (merge application {
        status: new-status
      }))
      
      (ok approved)
    )
  )
)

;; Distribute funds to approved application
(define-public (distribute-funds (application-id uint))
  (let (
    (application (unwrap! (map-get? applications application-id) ERR-APPLICATION-NOT-FOUND))
    (amount (get amount-requested application))
    (student (get student-address application))
  )
    (asserts! (var-get dao-initialized) ERR-INVALID-PARAMETERS)
    (asserts! (is-eq (get status application) STATUS-APPROVED) ERR-INVALID-STATUS)
    (asserts! (not (get funding-distributed application)) ERR-INVALID-STATUS)
    (asserts! (>= (var-get total-funds) amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Transfer funds to student
    (try! (as-contract (stx-transfer? amount tx-sender student)))
    
    ;; Update application as funded
    (map-set applications application-id (merge application {
      status: STATUS-FUNDED,
      funding-distributed: true
    }))
    
    ;; Update total funds
    (var-set total-funds (- (var-get total-funds) amount))
    
    ;; Clear student's active application
    (map-delete student-applications student)
    
    (ok amount)
  )
)

;; Administrative functions

;; Update minimum application amount (admin only)
(define-public (update-min-application-amount (new-amount uint))
  (begin
    (asserts! (is-eq tx-sender (var-get dao-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (> new-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= new-amount MAX-APPLICATION-AMOUNT) ERR-INVALID-AMOUNT)
    (var-set min-application-amount new-amount)
    (ok new-amount)
  )
)

;; Transfer admin rights (current admin only)
(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get dao-admin)) ERR-NOT-AUTHORIZED)
    (var-set dao-admin new-admin)
    (ok new-admin)
  )
)

;; Emergency withdraw function (admin only, for critical situations)
(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender (var-get dao-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (var-get total-funds) amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Transfer funds
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    
    ;; Update total funds
    (var-set total-funds (- (var-get total-funds) amount))
    
    (ok amount)
  )
)

;; Deactivate contributor (admin only, for violations)
(define-public (deactivate-contributor (contributor principal))
  (let (
    (current-data (unwrap! (map-get? contributors contributor) ERR-NOT-CONTRIBUTOR))
  )
    (asserts! (is-eq tx-sender (var-get dao-admin)) ERR-NOT-AUTHORIZED)
    
    ;; Update contributor status
    (map-set contributors contributor (merge current-data {
      is-active: false
    }))
    
    (ok true)
  )
)

;; Reactivate contributor (admin only)
(define-public (reactivate-contributor (contributor principal))
  (let (
    (current-data (unwrap! (map-get? contributors contributor) ERR-NOT-CONTRIBUTOR))
  )
    (asserts! (is-eq tx-sender (var-get dao-admin)) ERR-NOT-AUTHORIZED)
    
    ;; Update contributor status
    (map-set contributors contributor (merge current-data {
      is-active: true
    }))
    
    (ok true)
  )
)

;; title: scholar-dao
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

