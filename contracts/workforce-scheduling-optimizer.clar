;; Workforce Scheduling Optimizer Smart Contract
;; Optimize retail workforce scheduling and labor allocation, forecast staffing needs, 
;; balance coverage requirements, minimize labor costs, and ensure adequate customer service levels

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_EMPLOYEE (err u101))
(define-constant ERR_INVALID_SHIFT (err u102))
(define-constant ERR_INSUFFICIENT_COVERAGE (err u103))
(define-constant ERR_BUDGET_EXCEEDED (err u104))
(define-constant ERR_INVALID_DEPARTMENT (err u105))
(define-constant ERR_SHIFT_CONFLICT (err u106))
(define-constant ERR_INVALID_DATE (err u107))
(define-constant ERR_EMPLOYEE_NOT_AVAILABLE (err u108))

;; Shift types
(define-constant SHIFT_MORNING u1)
(define-constant SHIFT_AFTERNOON u2)
(define-constant SHIFT_EVENING u3)
(define-constant SHIFT_NIGHT u4)

;; Employee skill levels
(define-constant SKILL_TRAINEE u1)
(define-constant SKILL_ASSOCIATE u2)
(define-constant SKILL_SENIOR u3)
(define-constant SKILL_SUPERVISOR u4)
(define-constant SKILL_MANAGER u5)

;; Department types
(define-constant DEPT_SALES u1)
(define-constant DEPT_CASHIER u2)
(define-constant DEPT_WAREHOUSE u3)
(define-constant DEPT_CUSTOMER_SERVICE u4)
(define-constant DEPT_MANAGEMENT u5)

;; Data Maps

;; Employee registry with comprehensive information
(define-map employees
  { employee-id: uint }
  {
    name: (string-ascii 50),
    department: uint,
    skill-level: uint,
    hourly-rate: uint,
    availability: (list 7 bool), ;; Mon-Sun availability
    max-hours-week: uint,
    performance-score: uint, ;; 1-100
    is-active: bool,
    hire-date: uint,
    total-hours-worked: uint
  }
)

;; Shift schedule mapping
(define-map shift-schedule
  { date: uint, shift-type: uint, department: uint }
  {
    required-staff: uint,
    assigned-employees: (list 20 uint),
    total-assigned: uint,
    budget-allocated: uint,
    actual-cost: uint,
    coverage-status: uint, ;; 1: understaffed, 2: optimal, 3: overstaffed
    is-finalized: bool
  }
)

;; Department staffing requirements
(define-map department-requirements
  { department: uint, shift-type: uint }
  {
    min-staff: uint,
    max-staff: uint,
    preferred-skill-mix: (list 5 uint), ;; Distribution across skill levels
    priority-level: uint ;; 1-5, higher is more critical
  }
)

;; Employee shift assignments
(define-map employee-assignments
  { employee-id: uint, date: uint }
  {
    shift-type: uint,
    department: uint,
    hours-scheduled: uint,
    estimated-cost: uint,
    assignment-status: uint, ;; 1: scheduled, 2: confirmed, 3: completed
    overtime-hours: uint
  }
)

;; Weekly demand forecasts
(define-map demand-forecasts
  { week-start: uint, department: uint }
  {
    expected-traffic: (list 7 uint), ;; Daily traffic Mon-Sun
    staffing-multiplier: (list 7 uint), ;; Staffing need multiplier
    seasonal-adjustment: uint,
    special-events: (list 7 bool), ;; Special event days
    confidence-score: uint ;; 1-100
  }
)

;; Budget tracking per period
(define-map budget-tracking
  { period: uint, department: uint }
  {
    allocated-budget: uint,
    spent-amount: uint,
    projected-spend: uint,
    variance: int,
    cost-per-hour: uint
  }
)

;; Performance metrics
(define-map performance-metrics
  { period: uint, department: uint }
  {
    productivity-score: uint,
    customer-satisfaction: uint,
    labor-efficiency: uint,
    coverage-percentage: uint,
    overtime-percentage: uint
  }
)

;; Global variables for system state
(define-data-var next-employee-id uint u1)
(define-data-var current-period uint u1)
(define-data-var system-active bool true)
(define-data-var optimization-weight-cost uint u30)
(define-data-var optimization-weight-coverage uint u40)
(define-data-var optimization-weight-satisfaction uint u30)

;; Private Functions

;; Calculate weekly hours for an employee
(define-private (calculate-weekly-hours (employee-id uint) (week-start uint))
  (let (
    (day1 (default-to u0 (get hours-scheduled (map-get? employee-assignments { employee-id: employee-id, date: week-start }))))
    (day2 (default-to u0 (get hours-scheduled (map-get? employee-assignments { employee-id: employee-id, date: (+ week-start u1) }))))
    (day3 (default-to u0 (get hours-scheduled (map-get? employee-assignments { employee-id: employee-id, date: (+ week-start u2) }))))
    (day4 (default-to u0 (get hours-scheduled (map-get? employee-assignments { employee-id: employee-id, date: (+ week-start u3) }))))
    (day5 (default-to u0 (get hours-scheduled (map-get? employee-assignments { employee-id: employee-id, date: (+ week-start u4) }))))
    (day6 (default-to u0 (get hours-scheduled (map-get? employee-assignments { employee-id: employee-id, date: (+ week-start u5) }))))
    (day7 (default-to u0 (get hours-scheduled (map-get? employee-assignments { employee-id: employee-id, date: (+ week-start u6) }))))
  )
    (+ day1 (+ day2 (+ day3 (+ day4 (+ day5 (+ day6 day7))))))
  )
)

;; Calculate cost for a shift assignment
(define-private (calculate-shift-cost (employee-id uint) (hours uint))
  (match (map-get? employees { employee-id: employee-id })
    employee-data (* hours (get hourly-rate employee-data))
    u0
  )
)

;; Check if employee is available for a specific day
(define-private (check-employee-availability (employee-id uint) (day-of-week uint))
  (match (map-get? employees { employee-id: employee-id })
    employee-data
    (match (element-at? (get availability employee-data) day-of-week)
      available available
      false
    )
    false
  )
)

;; Calculate optimal staffing level based on demand
(define-private (calculate-optimal-staffing (department uint) (date uint) (shift-type uint))
  (let (
    (week-start (- date (mod date u7)))
    (day-of-week (mod date u7))
    (forecast-data (map-get? demand-forecasts { week-start: week-start, department: department }))
    (base-requirements (map-get? department-requirements { department: department, shift-type: shift-type }))
  )
    (match forecast-data
      forecast
      (match base-requirements
        requirements
        (match (element-at? (get expected-traffic forecast) day-of-week)
          traffic
          (match (element-at? (get staffing-multiplier forecast) day-of-week)
            multiplier
            (let (
              (base-staff (get min-staff requirements))
              (adjusted-staff (/ (* base-staff multiplier) u100))
              (final-staff (if (> adjusted-staff (get max-staff requirements))
                             (get max-staff requirements)
                             adjusted-staff))
            )
              final-staff
            )
            (get min-staff requirements)
          )
          (get min-staff requirements)
        )
        u1
      )
      u1
    )
  )
)

;; Validate shift assignment constraints
(define-private (validate-shift-assignment (employee-id uint) (date uint) (shift-type uint))
  (let (
    (employee-data (map-get? employees { employee-id: employee-id }))
    (day-of-week (mod date u7))
    (existing-assignment (map-get? employee-assignments { employee-id: employee-id, date: date }))
  )
    (and
      ;; Employee exists and is active
      (is-some employee-data)
      (get is-active (unwrap-panic employee-data))
      ;; Employee is available on this day
      (check-employee-availability employee-id day-of-week)
      ;; No existing assignment for this date
      (is-none existing-assignment)
    )
  )
)

;; Public Functions

;; Register a new employee
(define-public (register-employee 
    (name (string-ascii 50))
    (department uint)
    (skill-level uint)
    (hourly-rate uint)
    (availability (list 7 bool))
    (max-hours-week uint)
  )
  (let (
    (employee-id (var-get next-employee-id))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= department u5) ERR_INVALID_DEPARTMENT)
    (asserts! (<= skill-level u5) ERR_INVALID_EMPLOYEE)
    (asserts! (> hourly-rate u0) ERR_INVALID_EMPLOYEE)
    (asserts! (> max-hours-week u0) ERR_INVALID_EMPLOYEE)
    
    (map-set employees
      { employee-id: employee-id }
      {
        name: name,
        department: department,
        skill-level: skill-level,
        hourly-rate: hourly-rate,
        availability: availability,
        max-hours-week: max-hours-week,
        performance-score: u75, ;; Default starting performance
        is-active: true,
        hire-date: stacks-block-height,
        total-hours-worked: u0
      }
    )
    
    (var-set next-employee-id (+ employee-id u1))
    (ok employee-id)
  )
)

;; Set department staffing requirements
(define-public (set-department-requirements
    (department uint)
    (shift-type uint) 
    (min-staff uint)
    (max-staff uint)
    (preferred-skill-mix (list 5 uint))
    (priority-level uint)
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= department u5) ERR_INVALID_DEPARTMENT)
    (asserts! (<= shift-type u4) ERR_INVALID_SHIFT)
    (asserts! (> min-staff u0) ERR_INSUFFICIENT_COVERAGE)
    (asserts! (>= max-staff min-staff) ERR_INSUFFICIENT_COVERAGE)
    (asserts! (<= priority-level u5) ERR_INVALID_DEPARTMENT)
    
    (map-set department-requirements
      { department: department, shift-type: shift-type }
      {
        min-staff: min-staff,
        max-staff: max-staff,
        preferred-skill-mix: preferred-skill-mix,
        priority-level: priority-level
      }
    )
    (ok true)
  )
)

;; Create shift schedule for a specific date and shift
(define-public (create-shift-schedule
    (date uint)
    (shift-type uint)
    (department uint)
    (budget-allocated uint)
  )
  (let (
    (optimal-staff (calculate-optimal-staffing department date shift-type))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= shift-type u4) ERR_INVALID_SHIFT)
    (asserts! (<= department u5) ERR_INVALID_DEPARTMENT)
    (asserts! (> budget-allocated u0) ERR_BUDGET_EXCEEDED)
    
    (map-set shift-schedule
      { date: date, shift-type: shift-type, department: department }
      {
        required-staff: optimal-staff,
        assigned-employees: (list),
        total-assigned: u0,
        budget-allocated: budget-allocated,
        actual-cost: u0,
        coverage-status: u1, ;; Start as understaffed
        is-finalized: false
      }
    )
    (ok optimal-staff)
  )
)

;; Assign employee to a shift
(define-public (assign-employee-to-shift
    (employee-id uint)
    (date uint)
    (shift-type uint)
    (department uint)
    (hours-scheduled uint)
  )
  (let (
    (shift-key { date: date, shift-type: shift-type, department: department })
    (shift-data (unwrap! (map-get? shift-schedule shift-key) ERR_INVALID_SHIFT))
    (employee-data (unwrap! (map-get? employees { employee-id: employee-id }) ERR_INVALID_EMPLOYEE))
    (assignment-cost (calculate-shift-cost employee-id hours-scheduled))
    (new-total-cost (+ (get actual-cost shift-data) assignment-cost))
    (week-start (- date (mod date u7)))
    (current-weekly-hours (calculate-weekly-hours employee-id week-start))
    (new-weekly-hours (+ current-weekly-hours hours-scheduled))
    (overtime-hours (if (> new-weekly-hours u40) (- new-weekly-hours u40) u0))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (validate-shift-assignment employee-id date shift-type) ERR_EMPLOYEE_NOT_AVAILABLE)
    (asserts! (<= new-weekly-hours (get max-hours-week employee-data)) ERR_INVALID_EMPLOYEE)
    (asserts! (<= new-total-cost (get budget-allocated shift-data)) ERR_BUDGET_EXCEEDED)
    (asserts! (not (get is-finalized shift-data)) ERR_SHIFT_CONFLICT)
    
    ;; Create employee assignment
    (map-set employee-assignments
      { employee-id: employee-id, date: date }
      {
        shift-type: shift-type,
        department: department,
        hours-scheduled: hours-scheduled,
        estimated-cost: assignment-cost,
        assignment-status: u1, ;; Scheduled
        overtime-hours: overtime-hours
      }
    )
    
    ;; Update shift schedule
    (map-set shift-schedule
      shift-key
      {
        required-staff: (get required-staff shift-data),
        assigned-employees: (unwrap-panic (as-max-len? (append (get assigned-employees shift-data) employee-id) u20)),
        total-assigned: (+ (get total-assigned shift-data) u1),
        budget-allocated: (get budget-allocated shift-data),
        actual-cost: new-total-cost,
        coverage-status: (if (>= (+ (get total-assigned shift-data) u1) (get required-staff shift-data)) u2 u1),
        is-finalized: false
      }
    )
    
    (ok assignment-cost)
  )
)

;; Update demand forecast for a department
(define-public (update-demand-forecast
    (week-start uint)
    (department uint)
    (expected-traffic (list 7 uint))
    (staffing-multiplier (list 7 uint))
    (seasonal-adjustment uint)
    (special-events (list 7 bool))
    (confidence-score uint)
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= department u5) ERR_INVALID_DEPARTMENT)
    (asserts! (<= confidence-score u100) ERR_INVALID_DATE)
    
    (map-set demand-forecasts
      { week-start: week-start, department: department }
      {
        expected-traffic: expected-traffic,
        staffing-multiplier: staffing-multiplier,
        seasonal-adjustment: seasonal-adjustment,
        special-events: special-events,
        confidence-score: confidence-score
      }
    )
    (ok true)
  )
)

;; Finalize shift schedule after all assignments
(define-public (finalize-shift-schedule
    (date uint)
    (shift-type uint)
    (department uint)
  )
  (let (
    (shift-key { date: date, shift-type: shift-type, department: department })
    (shift-data (unwrap! (map-get? shift-schedule shift-key) ERR_INVALID_SHIFT))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (not (get is-finalized shift-data)) ERR_SHIFT_CONFLICT)
    (asserts! (>= (get total-assigned shift-data) (get required-staff shift-data)) ERR_INSUFFICIENT_COVERAGE)
    
    (map-set shift-schedule
      shift-key
      (merge shift-data { is-finalized: true })
    )
    (ok true)
  )
)

;; Update employee performance score
(define-public (update-employee-performance
    (employee-id uint)
    (performance-score uint)
  )
  (let (
    (employee-data (unwrap! (map-get? employees { employee-id: employee-id }) ERR_INVALID_EMPLOYEE))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= performance-score u100) ERR_INVALID_EMPLOYEE)
    
    (map-set employees
      { employee-id: employee-id }
      (merge employee-data { performance-score: performance-score })
    )
    (ok performance-score)
  )
)

;; Read-only functions for data access

(define-read-only (get-employee-info (employee-id uint))
  (map-get? employees { employee-id: employee-id })
)

(define-read-only (get-shift-schedule (date uint) (shift-type uint) (department uint))
  (map-get? shift-schedule { date: date, shift-type: shift-type, department: department })
)

(define-read-only (get-employee-assignment (employee-id uint) (date uint))
  (map-get? employee-assignments { employee-id: employee-id, date: date })
)

(define-read-only (get-demand-forecast (week-start uint) (department uint))
  (map-get? demand-forecasts { week-start: week-start, department: department })
)

(define-read-only (get-system-stats)
  {
    next-employee-id: (var-get next-employee-id),
    current-period: (var-get current-period),
    system-active: (var-get system-active),
    optimization-weights: {
      cost: (var-get optimization-weight-cost),
      coverage: (var-get optimization-weight-coverage),
      satisfaction: (var-get optimization-weight-satisfaction)
    }
  }
)
