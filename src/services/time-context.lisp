(in-package #:ailh-services)

(register-default-config-domain :time-context
  :description "Current date/time and US market-session prompt context."
  :fields
  (list
   (config-field-spec :enabled :boolean :default t
      :description "Inject the current date/time prompt section into the system prompt.")
   (config-field-spec :timezones :keyword-list :default '(:utc :us-eastern)
      :description "Ordered time zones to include: :UTC, :US-EASTERN, or :LOCAL.")
   (config-field-spec :market-session-p :boolean :default t
      :description "Include US equity weekday/session context (exchange holidays not evaluated).")))

(defparameter +time-context-timezone-choices+ '(:utc :us-eastern :local))

(defparameter +time-context-weekday-names+
  #("Monday" "Tuesday" "Wednesday" "Thursday" "Friday" "Saturday" "Sunday"))

(defclass time-context-config ()
  ((enabled-p :initarg :enabled-p
              :reader time-context-config-enabled-p)
   (timezones :initarg :timezones
              :reader %time-context-config-timezones)
   (market-session-p :initarg :market-session-p
                     :reader time-context-config-market-session-p))
  (:documentation "Validated current-date/time prompt context configuration."))

(defun time-context-config-timezones (config)
  "Return TIME-CONTEXT-CONFIG's configured time zones as a fresh list."
  (check-type config time-context-config)
  (copy-list (%time-context-config-timezones config)))

(defun %time-context-validate-boolean (value description)
  (unless (member value '(t nil) :test #'eq)
    (%runtime-invalid "~A must be T or NIL, got ~S." description value))
  value)

(defun make-time-context-config (&key
                                   (enabled-p (%runtime-schema-default :time-context :enabled))
                                   (timezones (%runtime-schema-default :time-context :timezones))
                                   (market-session-p (%runtime-schema-default :time-context :market-session-p)))
  "Create and validate a TIME-CONTEXT-CONFIG."
  (%time-context-validate-boolean enabled-p ":ENABLED")
  (%time-context-validate-boolean market-session-p ":MARKET-SESSION-P")
  (unless (and (config-proper-list-p timezones)
               (every #'keywordp timezones))
    (%runtime-invalid ":TIMEZONES must be a list of keywords, got ~S." timezones))
  (dolist (timezone timezones)
    (unless (member timezone +time-context-timezone-choices+ :test #'eq)
      (%runtime-invalid "Unsupported time zone ~S; expected one of ~{~S~^, ~}."
                        timezone +time-context-timezone-choices+)))
  (make-instance 'time-context-config
                 :enabled-p enabled-p
                 :timezones (copy-list timezones)
                 :market-session-p market-session-p))

(defun %runtime-normalize-time-context (value)
  (cond
    ((null value) (make-time-context-config))
    ((typep value 'time-context-config) value)
    ((listp value)
     (let ((normalized (%runtime-validate-domain-plist
                        value :time-context "Profile :TIME-CONTEXT")))
       (handler-case
           (let ((args '()))
             (flet ((maybe (key target)
                      (when (config-plist-key-p normalized key)
                        (setf args (append args (list target (getf normalized key)))))))
               (maybe :enabled :enabled-p)
               (maybe :timezones :timezones)
               (maybe :market-session-p :market-session-p))
             (apply #'make-time-context-config args))
         (invalid-runtime-config (condition) (error condition))
         (error (condition)
           (%runtime-invalid "Invalid Profile :TIME-CONTEXT configuration: ~A" condition)))))
    (t
     (%runtime-invalid "Profile :TIME-CONTEXT must be a plist or TIME-CONTEXT-CONFIG, got ~S."
                       value))))

(defun time-context-config-effective-plist (config)
  "Return a sanitized deterministic description of TIME-CONTEXT-CONFIG."
  (check-type config time-context-config)
  (list :enabled (time-context-config-enabled-p config)
        :timezones (time-context-config-timezones config)
        :market-session-p (time-context-config-market-session-p config)))

(defun %time-context-weekday-name (day-of-week)
  (if (and (integerp day-of-week) (<= 0 day-of-week 6))
      (aref +time-context-weekday-names+ day-of-week)
      "Unknown"))

(defun %time-context-format-datetime (year month day hour minute second)
  (format nil "~4,'0D-~2,'0D-~2,'0D ~2,'0D:~2,'0D:~2,'0D"
          year month day hour minute second))

(defun %time-context-format-offset (west-hours)
  (if (zerop west-hours)
      "UTC"
      (let* ((east-hours (- west-hours))
             (sign (if (>= east-hours 0) "+" "-"))
             (absolute (abs east-hours))
             (hours (truncate absolute))
             (minutes (round (* 60 (- absolute hours)))))
        (format nil "UTC~A~2,'0D:~2,'0D" sign hours minutes))))

(defun %time-context-utc-day-of-week (year month day)
  (nth-value 6
             (decode-universal-time
              (encode-universal-time 0 0 0 day month year 0) 0)))

(defun %time-context-nth-sunday (year month nth)
  (let ((offset (mod (- 6 (%time-context-utc-day-of-week year month 1)) 7)))
    (+ 1 offset (* (1- nth) 7))))

(defun %time-context-us-eastern-dst-p (universal-time)
  (let* ((year (nth-value 5 (decode-universal-time universal-time 0)))
         (start-day (%time-context-nth-sunday year 3 2))
         (end-day (%time-context-nth-sunday year 11 1))
         (start (encode-universal-time 0 0 7 start-day 3 year 0))
         (end (encode-universal-time 0 0 6 end-day 11 year 0)))
    (and (>= universal-time start) (< universal-time end))))

(defun %time-context-us-eastern-values (universal-time)
  (let* ((dst-p (%time-context-us-eastern-dst-p universal-time))
         (west-hours (if dst-p 4 5)))
    (multiple-value-bind (second minute hour day month year dow)
        (decode-universal-time universal-time west-hours)
      (list :dst-p dst-p
            :west-hours west-hours
            :second second
            :minute minute
            :hour hour
            :day day
            :month month
            :year year
            :dow dow))))

(defun %time-context-market-session-text (hour minute day-of-week)
  (let ((minutes (+ (* hour 60) minute)))
    (cond
      ((>= day-of-week 5) "closed (weekend)")
      ((< minutes (* 4 60)) "closed (outside extended hours)")
      ((< minutes (+ (* 9 60) 30)) "pre-market")
      ((< minutes (* 16 60)) "regular session")
      ((< minutes (* 20 60)) "after-hours")
      (t "closed (outside extended hours)"))))

(defun time-context-prompt-text
    (config &optional (universal-time (platform-universal-time)))
  "Render the current date/time and US market-session prompt text for CONFIG.

UNIVERSAL-TIME defaults to the current platform clock so tests or embedders can
inject a deterministic instant through the platform abstraction."
  (check-type config time-context-config)
  (unless (and (integerp universal-time) (>= universal-time 0))
    (%runtime-invalid "Time context universal time must be a non-negative integer, got ~S."
                      universal-time))
  (if (not (time-context-config-enabled-p config))
      ""
      (let ((timezones (time-context-config-timezones config))
            (lines '()))
        (flet ((add (line) (push line lines)))
          (when (member :utc timezones :test #'eq)
            (multiple-value-bind (second minute hour day month year dow)
                (decode-universal-time universal-time 0)
              (add (format nil "- UTC: ~A UTC (~A)"
                           (%time-context-format-datetime
                            year month day hour minute second)
                           (%time-context-weekday-name dow)))))
          (when (member :us-eastern timezones :test #'eq)
            (let ((eastern (%time-context-us-eastern-values universal-time)))
              (add (format nil "- US Eastern: ~A ~A (~A, ~A)"
                           (%time-context-format-datetime
                            (getf eastern :year) (getf eastern :month)
                            (getf eastern :day) (getf eastern :hour)
                            (getf eastern :minute) (getf eastern :second))
                           (if (getf eastern :dst-p) "EDT" "EST")
                           (%time-context-weekday-name (getf eastern :dow))
                           (if (getf eastern :dst-p) "UTC-04:00" "UTC-05:00")))))
          (when (member :local timezones :test #'eq)
            (multiple-value-bind (second minute hour day month year dow dst tz)
                (decode-universal-time universal-time)
              (let ((west-hours (if dst (1- tz) tz)))
                (add (format nil "- Local: ~A (~A, ~A)"
                             (%time-context-format-datetime
                              year month day hour minute second)
                             (%time-context-weekday-name dow)
                             (%time-context-format-offset west-hours))))))
          (when (time-context-config-market-session-p config)
            (let* ((eastern (%time-context-us-eastern-values universal-time))
                   (dow (getf eastern :dow))
                   (phase (%time-context-market-session-text
                           (getf eastern :hour) (getf eastern :minute) dow)))
              (add (format nil "- US equity market context: ~A ~A; current session phase: ~A (regular session weekdays 09:30-16:00 ET; exchange holidays are not evaluated)."
                           (if (>= dow 5) "weekend" "weekday")
                           (%time-context-weekday-name dow)
                           phase)))))
        (if (null lines)
            ""
            (with-output-to-string (stream)
              (write-string "Current date/time context (authoritative temporal reference):" stream)
              (terpri stream)
              (dolist (line (nreverse lines))
                (write-string line stream)
                (terpri stream))
              (write-string "Use these timestamps when interpreting \"latest\" or \"current\" information. Do not assume prices, filings, news, or market status are current without checking source timestamps and retrieving live data when tools are available; state data as-of dates separately from retrieval time." stream))))))

(defun make-time-context-prompt-section (config)
  "Build the dynamic :TIME-CONTEXT prompt section for CONFIG."
  (check-type config time-context-config)
  (make-prompt-section
   :name :time-context
   :cacheable-p nil
   :metadata (list :source :runtime
                   :kind :time-context
                   :timezones (time-context-config-timezones config)
                   :market-session-p (time-context-config-market-session-p config))
   :content (lambda (context)
              (declare (ignore context))
              (let ((text (time-context-prompt-text config)))
                (and (plusp (length text)) text)))))

(defun %runtime-install-time-context-prompt-section (registry config)
  "Install the time-context section in REGISTRY unless one is already present."
  (check-type registry prompt-section-registry)
  (check-type config time-context-config)
  (when (and (time-context-config-enabled-p config)
             (null (prompt-registry-find registry :time-context)))
    (prompt-registry-register registry
                              (make-time-context-prompt-section config)))
  registry)
