(in-package #:ailh-identity)

(defparameter +identity-types+
  '(:human :agent :service :runtime :plugin :tool-provider :external-agent :system)
  "RFC-0023 identity types.")

(defparameter +identity-statuses+
  '(:active :verified :suspended :revoked :expired :disabled)
  "RFC-0023 identity lifecycle statuses.")

(defparameter +tenant-isolation-levels+
  '(:logical :dedicated-runtime :dedicated-infrastructure)
  "RFC-0023 tenant isolation modes T1, T2, and T3.")

(defparameter +tenant-statuses+
  '(:active :suspended :revoked :disabled)
  "RFC-0023 tenant lifecycle statuses.")

(defparameter +trust-levels+
  '(:unknown :identified :verified :approved :managed :system-trusted)
  "RFC-0023 trust levels T0 through T5; trust never grants permissions.")

(defparameter +trust-domains+
  '(:platform :tenant :organization :plugin :marketplace
    :external-service :execution)
  "RFC-0023 trust domains.")

(defparameter +trust-decisions+
  '(:trusted :conditionally-trusted :untrusted :unknown :revoked :indeterminate)
  "RFC-0023 trust evaluation decisions.")

(defparameter +delegation-statuses+
  '(:active :accepted :rejected :revoked :expired)
  "RFC-0023 delegation lifecycle statuses.")

(defparameter +federation-statuses+
  '(:pending :active :verified :revoked)
  "RFC-0023 federation lifecycle statuses.")

(defparameter +trusted-tenant-context-creators+
  '(:identity-service :trusted-identity-service :runtime :trusted-runtime
    :bootstrap-host :trusted-system)
  "Trusted system identities allowed to create a TTC (tenant context).

Callers cannot supply a tenant id through prompts, tool arguments, or external
requests and expect it to become trusted; only these creators, an
IDENTITY-SERVICE instance, or trusted host/runtime code may construct one.")

(defparameter +identity-event-types+
  '(:identity/registered
    :identity/verified
    :identity/activated
    :identity/suspended
    :identity/revoked
    :identity/credential-rotated
    :identity/credential-revoked
    :principal/created
    :principal/updated
    :principal/disabled
    :tenant/created
    :tenant/updated
    :tenant/suspended
    :tenant/revoked
    :tenant/membership-created
    :tenant/membership-revoked
    :delegation/created
    :delegation/accepted
    :delegation/rejected
    :delegation/revoked
    :trust/evaluated
    :trust/updated
    :trust/revoked
    :federation/created
    :federation/verified
    :federation/revoked)
  "RFC-0023 domain event types registered by AILH-IDENTITY.")

(defun %proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %proper-plist-p (value)
  (and (%proper-list-p value)
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %identifier-p (value)
  (or (keywordp value)
      (and value (symbolp value))
      (%non-empty-string-p value)))

(defun %safe-data-p (value)
  (cond
    ((null value) t)
    ((member value '(t) :test #'eq) t)
    ((or (keywordp value) (and (symbolp value) value)) t)
    ((or (stringp value) (realp value) (characterp value)) t)
    ((and (vectorp value) (not (stringp value)))
     (every #'%safe-data-p value))
    ((consp value)
     (and (%proper-list-p value)
          (every #'%safe-data-p value)))
    (t nil)))

(defun %copy-safe-data (value)
  (cond
    ((null value) nil)
    ((or (keywordp value) (symbolp value) (realp value) (characterp value))
     value)
    ((stringp value) (copy-seq value))
    ((and (vectorp value) (not (stringp value)))
     (map 'list #'%copy-safe-data value))
    ((consp value)
     (mapcar #'%copy-safe-data value))
    (t value)))

(defun %sensitive-key-p (key)
  (when key
    (let ((name (string-upcase (symbol-name key))))
      (or (search "SECRET" name)
          (search "TOKEN" name)
          (search "PASSWORD" name)
          (search "API-KEY" name)
          (search "APIKEY" name)
          (search "AUTHORIZATION" name)
          (search "CREDENTIAL" name)
          (search "PRIVATE-KEY" name)
          (search "ACCESS-KEY" name)))))

(defun %redact-value (value &optional key)
  (cond
    ((and key (%sensitive-key-p key)) "[REDACTED]")
    ((null value) nil)
    ((or (keywordp value) (and (symbolp value) value)) value)
    ((realp value) value)
    ((characterp value) value)
    ((stringp value) (copy-seq value))
    ((and (vectorp value) (not (stringp value)))
     (map 'list #'%redact-value value))
    ((consp value)
     (if (%proper-plist-p value)
         (loop for (entry-key entry-value) on value by #'cddr
               append (list entry-key (%redact-value entry-value entry-key)))
         (mapcar #'%redact-value value)))
    (t "[REDACTED]")))

(defun %redact-plist (plist)
  (if (or (null plist) (%proper-plist-p plist))
      (%redact-value (copy-tree plist))
      (error 'identity-invalid
             :reason (format nil "Expected NIL or a property list, got ~S."
                             plist))))

(defun %safe-copy-plist (plist description)
  (unless (or (null plist) (%safe-data-p plist))
    (error 'identity-invalid
           :reason (format nil "~A must contain only safe data, got ~S."
                           description plist)))
  (%copy-safe-data plist))

(defun %ensure-member (value allowed condition-type description)
  (unless (member value allowed :test #'eq)
    (error condition-type
           :reason (format nil "~A must be one of ~S, got ~S."
                           description allowed value)))
  value)

(defun %time-value-p (value)
  (and (realp value) (not (minusp value))))

(defun %normalize-time (value now)
  (cond
    ((null value) now)
    ((%time-value-p value) value)
    (t (error 'identity-invalid
              :reason (format nil "Time value must be a non-negative real or NIL, got ~S."
                              value)))))

(defun %normalize-optional-time (value description)
  (unless (or (null value) (%time-value-p value))
    (error 'identity-invalid
           :reason (format nil "~A must be NIL or a non-negative real, got ~S."
                           description value)))
  value)

(defun %normalize-actions (actions description)
  (when actions
    (unless (and (%proper-list-p actions) actions)
      (error 'delegation-invalid
             :reason (format nil "~A must be a non-empty proper list of identifiers, got ~S."
                             description actions)))
    (dolist (action actions)
      (unless (%identifier-p action)
        (error 'delegation-invalid
               :reason (format nil "~A entries must be identifiers, got ~S."
                               description action)))))
  (copy-list actions))

(defun %actions-subset-p (child parent)
  (or (member :all parent :test #'eq)
      (member '* parent :test #'equal)
      (every (lambda (action)
               (or (eq action :all)
                   (equal action '*)
                   (member action parent :test #'equal)))
             child)))

(defun %plist-keys (plist)
  (loop for (key nil) on plist by #'cddr collect key))

(defun %merge-plists (&rest plists)
  (let ((result '()))
    (dolist (plist plists)
      (when plist
        (loop for (key value) on plist by #'cddr
              do (setf (getf result key) value))))
    result))

(defun %remove-plist-key (plist key)
  (let ((result '()))
    (loop for (entry-key entry-value) on plist by #'cddr
          unless (eq entry-key key)
            do (setf result (append result (list entry-key entry-value))))
    result))

(defun %hash-values (table)
  (loop for value being the hash-values of table collect value))

(defun %new-id (prefix)
  (format nil "~A-~A" prefix (gensym "ID-")))

(defun %emit-domain-event (service type payload)
  (when service
    (let ((sink (identity-service-event-sink service)))
      (when sink
        (funcall sink type payload))))
  payload)
