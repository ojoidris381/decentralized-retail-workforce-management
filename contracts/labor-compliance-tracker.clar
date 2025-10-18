;; Labor Compliance Tracker Smart Contract
;; Track retail labor compliance and employment regulations, manage break schedules,
;; ensure labor law adherence, track overtime, and maintain workforce compliance

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_EMPLOYEE (err u201))
(define-constant ERR_INVALID_RULE (err u202))
(define-constant ERR_COMPLIANCE_VIOLATION (err u203))
(define-constant ERR_INVALID_BREAK (err u204))
(define-constant ERR_INVALID_TIMECARD (err u205))
(define-constant ERR_OVERTIME_LIMIT (err u206))
(define-constant ERR_INSUFFICIENT_REST (err u207))
(define-constant ERR_INVALID_SCHEDULE (err u208))

;; Compliance rule types
(define-constant RULE_BREAK_MINIMUM u1)
(define-constant RULE_BREAK_MAXIMUM u2)
(define-constant RULE_MEAL_PERIOD u3)
(define-constant RULE_REST_PERIOD u4)
(define-constant RULE_OVERTIME_DAILY u5)
(define-constant RULE_OVERTIME_WEEKLY u6)
(define-constant RULE_CONSECUTIVE_DAYS u7)
(define-constant RULE_MINIMUM_REST_BETWEEN u8)

;; Violation severity levels
(define-constant SEVERITY_LOW u1)
(define-constant SEVERITY_MEDIUM u2)
(define-constant SEVERITY_HIGH u3)
(define-constant SEVERITY_CRITICAL u4)

;; Break types
(define-constant BREAK_REST u1)
(define-constant BREAK_MEAL u2)
(define-constant BREAK_PAID u3)
(define-constant BREAK_UNPAID u4)

;; Employee status types
(define-constant STATUS_FULL_TIME u1)
(define-constant STATUS_PART_TIME u2)
(define-constant STATUS_TEMPORARY u3)
(define-constant STATUS_CONTRACTOR u4)

;; Data Maps

;; Compliance rules configuration
(define-map compliance-rules
  { rule-id: uint }
  {
    rule-type: uint,
    description: (string-ascii 200),
    minimum-value: uint, ;; Minutes for time-based rules
    maximum-value: uint,
    applies-to-status: (list 4 uint), ;; Employee status types this rule applies to
    jurisdiction: (string-ascii 50), ;; State/country jurisdiction
    effective-date: uint,
    penalty-amount: uint,
    is-active: bool
  }
)

;; Employee compliance profiles
(define-map employee-compliance
  { employee-id: uint }
  {
    employment-status: uint,
    hire-date: uint,
    jurisdiction: (string-ascii 50),
    applicable-rules: (list 20 uint),
    exemptions: (list 10 uint), ;; Rule exemptions
    last-compliance-check: uint,
    violation-count: uint,
    total-penalty-amount: uint
  }
)

;; Daily time tracking
(define-map daily-timecards
  { employee-id: uint, date: uint }
  {
    clock-in: uint, ;; Time in minutes from midnight
    clock-out: uint,
    total-hours: uint,
    break-periods: (list 10 { start: uint, end: uint, type: uint }),
    overtime-hours: uint,
    is-validated: bool,
    validator: principal
  }
)

;; Break schedule tracking
(define-map break-schedules
  { employee-id: uint, date: uint }
  {
    required-breaks: (list 10 { type: uint, duration: uint, latest-time: uint }),
    taken-breaks: (list 10 { type: uint, duration: uint, start-time: uint }),
    compliance-status: uint, ;; 1: compliant, 2: minor violation, 3: major violation
    missed-breaks: uint,
    break-violations: (list 10 uint) ;; Rule IDs violated
  }
)

;; Compliance violations record
(define-map compliance-violations
  { violation-id: uint }
  {
    employee-id: uint,
    rule-id: uint,
    date: uint,
    severity: uint,
    description: (string-ascii 300),
    penalty-amount: uint,
    is-resolved: bool,
    resolution-date: uint,
    corrective-action: (string-ascii 200)
  }
)

;; Weekly compliance summaries
(define-map weekly-compliance
  { employee-id: uint, week-start: uint }
  {
    total-hours: uint,
    overtime-hours: uint,
    days-worked: uint,
    consecutive-days: uint,
    break-compliance-rate: uint, ;; Percentage
    violations: (list 20 uint), ;; Violation IDs
    compliance-score: uint ;; 1-100
  }
)

;; Regulatory reporting data
(define-map regulatory-reports
  { period: uint, jurisdiction: (string-ascii 50) }
  {
    total-employees: uint,
    total-violations: uint,
    total-penalties: uint,
    overtime-hours: uint,
    compliance-rate: uint,
    report-generated: uint,
    submitted-to-authority: bool
  }
)

;; Audit trail for compliance actions
(define-map audit-trail
  { audit-id: uint }
  {
    timestamp: uint,
    action-type: (string-ascii 50),
    employee-id: uint,
    rule-id: uint,
    old-value: (string-ascii 100),
    new-value: (string-ascii 100),
    initiated-by: principal,
    reason: (string-ascii 200)
  }
)

;; Global system variables
(define-data-var next-rule-id uint u1)
(define-data-var next-violation-id uint u1)
(define-data-var next-audit-id uint u1)
(define-data-var compliance-check-frequency uint u1440) ;; Daily in minutes
(define-data-var automatic-violation-detection bool true)
(define-data-var penalty-calculation-enabled bool true)

;; Private Functions

;; Calculate break requirements based on hours worked
(define-private (calculate-required-breaks (hours-worked uint) (employee-status uint))
  (let (
    (meal-break-required (>= hours-worked u360)) ;; 6+ hours requires meal break
    (rest-breaks (/ hours-worked u240)) ;; One 15-min break per 4 hours
  )
    (if meal-break-required
      (+ rest-breaks u1) ;; Add meal break
      rest-breaks
    )
  )
)

;; Check if break timing complies with rules
(define-private (validate-break-timing (break-start uint) (shift-start uint) (shift-duration uint))
  (let (
    (break-time-from-start (- break-start shift-start))
    (mid-shift-time (/ shift-duration u2))
    (acceptable-window u120) ;; 2-hour window around mid-shift
  )
    (and
      (>= break-time-from-start (- mid-shift-time acceptable-window))
      (<= break-time-from-start (+ mid-shift-time acceptable-window))
    )
  )
)

;; Calculate overtime based on daily and weekly limits
(define-private (calculate-overtime (daily-hours uint) (weekly-hours uint) (employee-status uint))
  (let (
    (daily-ot (if (> daily-hours u480) (- daily-hours u480) u0)) ;; Over 8 hours daily
    (weekly-ot (if (> weekly-hours u2400) (- weekly-hours u2400) u0)) ;; Over 40 hours weekly
  )
    (if (> daily-ot weekly-ot) daily-ot weekly-ot)
  )
)

;; Check consecutive working days violation
(define-private (check-consecutive-days (employee-id uint) (current-date uint) (max-consecutive uint))
  (let (
    (days-back u7) ;; Check last 7 days
    (consecutive-count u0)
  )
    ;; Simplified check - would iterate through previous days in full implementation
    (<= consecutive-count max-consecutive)
  )
)

;; Validate minimum rest between shifts
(define-private (validate-rest-between-shifts (last-shift-end uint) (current-shift-start uint) (min-rest-hours uint))
  (let (
    (rest-time (- current-shift-start last-shift-end))
    (min-rest-minutes (* min-rest-hours u60))
  )
    (>= rest-time min-rest-minutes)
  )
)

;; Calculate compliance score based on violations
(define-private (calculate-compliance-score (violation-count uint) (total-possible-violations uint))
  (if (is-eq total-possible-violations u0)
    u100
    (let (
      (violation-rate (/ (* violation-count u100) total-possible-violations))
      (compliance-rate (- u100 violation-rate))
    )
      (if (> compliance-rate u100) u100 compliance-rate)
    )
  )
)

;; Public Functions

;; Create a new compliance rule
(define-public (create-compliance-rule
    (rule-type uint)
    (description (string-ascii 200))
    (minimum-value uint)
    (maximum-value uint)
    (applies-to-status (list 4 uint))
    (jurisdiction (string-ascii 50))
    (penalty-amount uint)
  )
  (let (
    (rule-id (var-get next-rule-id))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= rule-type u8) ERR_INVALID_RULE)
    (asserts! (> penalty-amount u0) ERR_INVALID_RULE)
    
    (map-set compliance-rules
      { rule-id: rule-id }
      {
        rule-type: rule-type,
        description: description,
        minimum-value: minimum-value,
        maximum-value: maximum-value,
        applies-to-status: applies-to-status,
        jurisdiction: jurisdiction,
        effective-date: stacks-block-height,
        penalty-amount: penalty-amount,
        is-active: true
      }
    )
    
    (var-set next-rule-id (+ rule-id u1))
    (ok rule-id)
  )
)

;; Register employee compliance profile
(define-public (register-employee-compliance
    (employee-id uint)
    (employment-status uint)
    (jurisdiction (string-ascii 50))
    (applicable-rules (list 20 uint))
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= employment-status u4) ERR_INVALID_EMPLOYEE)
    
    (map-set employee-compliance
      { employee-id: employee-id }
      {
        employment-status: employment-status,
        hire-date: stacks-block-height,
        jurisdiction: jurisdiction,
        applicable-rules: applicable-rules,
        exemptions: (list),
        last-compliance-check: stacks-block-height,
        violation-count: u0,
        total-penalty-amount: u0
      }
    )
    (ok true)
  )
)

;; Record daily timecard with break tracking
(define-public (record-daily-timecard
    (employee-id uint)
    (date uint)
    (clock-in uint)
    (clock-out uint)
    (break-periods (list 10 { start: uint, end: uint, type: uint }))
  )
  (let (
    (total-minutes (- clock-out clock-in))
    (break-minutes (fold + (map get-break-duration break-periods) u0))
    (working-minutes (- total-minutes break-minutes))
    (working-hours (/ working-minutes u60))
    (overtime-hours (if (> working-hours u8) (- working-hours u8) u0))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> clock-out clock-in) ERR_INVALID_TIMECARD)
    
    (map-set daily-timecards
      { employee-id: employee-id, date: date }
      {
        clock-in: clock-in,
        clock-out: clock-out,
        total-hours: working-hours,
        break-periods: break-periods,
        overtime-hours: overtime-hours,
        is-validated: false,
        validator: tx-sender
      }
    )
    (ok working-hours)
  )
)

;; Helper function to get break duration
(define-private (get-break-duration (break-period { start: uint, end: uint, type: uint }))
  (- (get end break-period) (get start break-period))
)

;; Schedule required breaks for an employee
(define-public (schedule-employee-breaks
    (employee-id uint)
    (date uint)
    (shift-start uint)
    (shift-duration uint)
  )
  (let (
    (hours-worked (/ shift-duration u60))
    (employee-profile (unwrap! (map-get? employee-compliance { employee-id: employee-id }) ERR_INVALID_EMPLOYEE))
    (required-break-count (calculate-required-breaks shift-duration (get employment-status employee-profile)))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> shift-duration u0) ERR_INVALID_SCHEDULE)
    
    ;; Create break schedule based on shift duration
    (let (
      (required-breaks 
        (if (>= hours-worked u6)
          (list 
            { type: BREAK_REST, duration: u15, latest-time: (+ shift-start u240) }
            { type: BREAK_MEAL, duration: u30, latest-time: (+ shift-start (/ shift-duration u2)) }
            { type: BREAK_REST, duration: u15, latest-time: (+ shift-start (* shift-duration u3) (/ u1 u4)) }
          )
          (list 
            { type: BREAK_REST, duration: u15, latest-time: (+ shift-start (/ shift-duration u2)) }
          )
        )
      )
    )
      (map-set break-schedules
        { employee-id: employee-id, date: date }
        {
          required-breaks: required-breaks,
          taken-breaks: (list),
          compliance-status: u1, ;; Initially compliant
          missed-breaks: u0,
          break-violations: (list)
        }
      )
      (ok (len required-breaks))
    )
  )
)

;; Record a compliance violation
(define-public (record-compliance-violation
    (employee-id uint)
    (rule-id uint)
    (date uint)
    (severity uint)
    (description (string-ascii 300))
  )
  (let (
    (violation-id (var-get next-violation-id))
    (rule-data (unwrap! (map-get? compliance-rules { rule-id: rule-id }) ERR_INVALID_RULE))
    (employee-profile (unwrap! (map-get? employee-compliance { employee-id: employee-id }) ERR_INVALID_EMPLOYEE))
    (penalty-amount (get penalty-amount rule-data))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= severity u4) ERR_COMPLIANCE_VIOLATION)
    
    ;; Record the violation
    (map-set compliance-violations
      { violation-id: violation-id }
      {
        employee-id: employee-id,
        rule-id: rule-id,
        date: date,
        severity: severity,
        description: description,
        penalty-amount: penalty-amount,
        is-resolved: false,
        resolution-date: u0,
        corrective-action: ""
      }
    )
    
    ;; Update employee violation count
    (map-set employee-compliance
      { employee-id: employee-id }
      (merge employee-profile 
        { 
          violation-count: (+ (get violation-count employee-profile) u1),
          total-penalty-amount: (+ (get total-penalty-amount employee-profile) penalty-amount)
        }
      )
    )
    
    (var-set next-violation-id (+ violation-id u1))
    (ok violation-id)
  )
)

;; Run compliance check for an employee
(define-public (run-compliance-check
    (employee-id uint)
    (date uint)
  )
  (let (
    (employee-profile (unwrap! (map-get? employee-compliance { employee-id: employee-id }) ERR_INVALID_EMPLOYEE))
    (timecard (map-get? daily-timecards { employee-id: employee-id, date: date }))
    (break-schedule (map-get? break-schedules { employee-id: employee-id, date: date }))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Check if timecard exists
    (ok (match timecard
      card
      (let (
        (overtime-hours (get overtime-hours card))
        (total-hours (get total-hours card))
        (violations-found u0)
      )
        ;; Check overtime limits
        (if (> overtime-hours u4) ;; More than 4 hours overtime
          (begin
            (unwrap-panic (record-compliance-violation
              employee-id
              u5 ;; Overtime rule
              date
              SEVERITY_HIGH
              "Excessive daily overtime hours"
            ))
            (+ violations-found u1)
          )
          violations-found
        )
      )
      u0 ;; No timecard found
    ))
  )
)

;; Generate weekly compliance summary
(define-public (generate-weekly-summary
    (employee-id uint)
    (week-start uint)
  )
  (let (
    (employee-profile (unwrap! (map-get? employee-compliance { employee-id: employee-id }) ERR_INVALID_EMPLOYEE))
    ;; In a full implementation, this would aggregate data from the week
    (total-hours u40)
    (overtime-hours u5)
    (days-worked u5)
    (violation-count (get violation-count employee-profile))
    (compliance-score (calculate-compliance-score violation-count u10))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set weekly-compliance
      { employee-id: employee-id, week-start: week-start }
      {
        total-hours: total-hours,
        overtime-hours: overtime-hours,
        days-worked: days-worked,
        consecutive-days: days-worked, ;; Simplified
        break-compliance-rate: u95,
        violations: (list),
        compliance-score: compliance-score
      }
    )
    (ok compliance-score)
  )
)

;; Resolve a compliance violation
(define-public (resolve-violation
    (violation-id uint)
    (corrective-action (string-ascii 200))
  )
  (let (
    (violation-data (unwrap! (map-get? compliance-violations { violation-id: violation-id }) ERR_COMPLIANCE_VIOLATION))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (not (get is-resolved violation-data)) ERR_COMPLIANCE_VIOLATION)
    
    (map-set compliance-violations
      { violation-id: violation-id }
      (merge violation-data 
        {
          is-resolved: true,
          resolution-date: stacks-block-height,
          corrective-action: corrective-action
        }
      )
    )
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-compliance-rule (rule-id uint))
  (map-get? compliance-rules { rule-id: rule-id })
)

(define-read-only (get-employee-compliance (employee-id uint))
  (map-get? employee-compliance { employee-id: employee-id })
)

(define-read-only (get-daily-timecard (employee-id uint) (date uint))
  (map-get? daily-timecards { employee-id: employee-id, date: date })
)

(define-read-only (get-break-schedule (employee-id uint) (date uint))
  (map-get? break-schedules { employee-id: employee-id, date: date })
)

(define-read-only (get-compliance-violation (violation-id uint))
  (map-get? compliance-violations { violation-id: violation-id })
)

(define-read-only (get-weekly-summary (employee-id uint) (week-start uint))
  (map-get? weekly-compliance { employee-id: employee-id, week-start: week-start })
)

(define-read-only (get-system-settings)
  {
    next-rule-id: (var-get next-rule-id),
    next-violation-id: (var-get next-violation-id),
    compliance-check-frequency: (var-get compliance-check-frequency),
    automatic-violation-detection: (var-get automatic-violation-detection),
    penalty-calculation-enabled: (var-get penalty-calculation-enabled)
  }
)
