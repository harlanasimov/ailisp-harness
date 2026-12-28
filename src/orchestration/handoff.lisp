(in-package #:ailh-orchestration)

;;; Delegation contexts and handoff requests

(defclass delegation-context ()
  ((id :initarg :id :reader delegation-context-id)
   (parent :initarg :parent :initform nil :reader delegation-context-parent)
   (root-id :initarg :root-id :reader delegation-context-root-id)
   (depth :initarg :depth :reader delegation-context-depth)
   (max-depth :initarg :max-depth :reader delegation-context-max-depth)
   (metadata :initarg :metadata :initform nil :reader %delegation-context-metadata))
  (:documentation "Immutable delegation path with a nestable depth limit."))

(defun %delegation-invalid (reason)
  (error 'invalid-delegation-context :reason reason))

(defun %delegation-id-valid-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun make-delegation-context (&key id parent (depth 0) max-depth root-id metadata)
  "Create a delegation context, optionally as a child of PARENT.

Child depth is parent depth + 1 and signals DELEGATION-DEPTH-EXCEEDED when the
parent's remaining delegation capacity is exhausted."
  (when parent
    (check-type parent delegation-context)
    (setf depth (1+ (delegation-context-depth parent))
          max-depth (or max-depth (delegation-context-max-depth parent))
          root-id (or root-id (delegation-context-root-id parent))))
  (unless (or (null max-depth) (and (integerp max-depth) (>= max-depth 0)))
    (%delegation-invalid
     (format nil "Delegation max depth must be a non-negative integer, got ~S." max-depth)))
  (let ((effective-max-depth (or max-depth 2)))
    (unless (and (integerp depth) (>= depth 0))
      (%delegation-invalid
       (format nil "Delegation depth must be a non-negative integer, got ~S." depth)))
    (when (> depth effective-max-depth)
      (error 'delegation-depth-exceeded :depth depth :limit effective-max-depth))
    (let ((effective-id (or id (format nil "delegation-~A" (gensym "D-")))))
      (unless (%delegation-id-valid-p effective-id)
        (%delegation-invalid
         (format nil "Delegation context id must be a symbol or non-empty string, got ~S."
                 id)))
      (make-instance 'delegation-context
                     :id effective-id
                     :parent parent
                     :root-id (or root-id effective-id)
                     :depth depth
                     :max-depth effective-max-depth
                     :metadata (%require-safe-data
                                metadata "Delegation context metadata"
                                (lambda (reason)
                                  (error 'invalid-delegation-context :reason reason)))))))

(defun delegation-context-metadata (context)
  "Return a fresh copy of CONTEXT's metadata plist."
  (check-type context delegation-context)
  (%copy-data (%delegation-context-metadata context)))

(defun delegation-context-can-delegate-p (context)
  "Return true when CONTEXT still permits another delegation step."
  (check-type context delegation-context)
  (< (delegation-context-depth context)
     (delegation-context-max-depth context)))

(defun delegation-context-child (context &key id metadata)
  "Create a child delegation context beneath CONTEXT."
  (check-type context delegation-context)
  (unless (delegation-context-can-delegate-p context)
    (error 'delegation-depth-exceeded
           :depth (1+ (delegation-context-depth context))
           :limit (delegation-context-max-depth context)))
  (make-delegation-context :id id :parent context :metadata metadata))

(defun delegation-context-chain (context)
  "Return the delegation chain from CONTEXT up to its root."
  (check-type context delegation-context)
  (loop for current = context then (delegation-context-parent current)
        while current collect current))

(defun delegation-context-data (context)
  "Return a portable plist representation of CONTEXT."
  (check-type context delegation-context)
  (list :id (delegation-context-id context)
        :parent-id (and (delegation-context-parent context)
                        (delegation-context-id (delegation-context-parent context)))
        :root-id (delegation-context-root-id context)
        :depth (delegation-context-depth context)
        :max-depth (delegation-context-max-depth context)
        :metadata (%copy-data (%delegation-context-metadata context))))

;;; Handoff requests

(defparameter +handoff-transitions+
  '((:requested :accepted)
    (:requested :rejected)
    (:requested :cancelled)
    (:accepted :completed)
    (:accepted :failed)
    (:accepted :cancelled)))

(defclass handoff-request ()
  ((id :initarg :id :reader handoff-id)
   (from-agent :initarg :from-agent :reader handoff-from-agent)
   (to-agent :initarg :to-agent :reader handoff-to-agent)
   (task :initarg :task :reader handoff-task)
   (run-id :initarg :run-id :initform nil :reader handoff-run-id)
   (context :initarg :context :initform nil :reader %handoff-context)
   (artifacts :initarg :artifacts :initform nil :reader %handoff-artifacts)
   (budget :initarg :budget :initform nil :reader handoff-budget)
   (capability-grants :initarg :capability-grants :initform nil
                      :reader %handoff-capability-grants)
   (delegation-context :initarg :delegation-context :initform nil
                       :reader handoff-delegation-context)
   (status :initarg :status :initform :requested :accessor handoff-status)
   (reason :initarg :reason :initform nil :accessor handoff-reason)
   (result :initarg :result :initform nil :accessor handoff-result)
   (metadata :initarg :metadata :initform nil :reader %handoff-metadata)
   (created-at :initarg :created-at :reader handoff-created-at)
   (history :initarg :history :initform nil :accessor %handoff-history))
  (:documentation "Explicit task handoff between two orchestration agents."))

(defun %handoff-invalid (reason)
  (error 'invalid-handoff :reason reason))

(defun make-handoff-request (&key id from-agent to-agent task context artifacts
                                  budget capability-grants delegation-context metadata
                                  created-at status reason result history run-id)
  "Create a validated handoff request in the :REQUESTED state by default."
  (unless (or (null id) (%orchestration-non-empty-string-p id))
    (%handoff-invalid
     (format nil "Handoff id must be NIL or a non-empty string, got ~S." id)))
  (unless (and from-agent (symbolp from-agent))
    (%handoff-invalid
     (format nil "Handoff from-agent must be a non-NIL symbol, got ~S." from-agent)))
  (unless (and to-agent (symbolp to-agent))
    (%handoff-invalid
     (format nil "Handoff to-agent must be a non-NIL symbol, got ~S." to-agent)))
  (unless (stringp task)
    (%handoff-invalid (format nil "Handoff task must be a string, got ~S." task)))
  (unless (or (null run-id)
              (%orchestration-non-empty-string-p run-id)
              (and run-id (symbolp run-id)))
    (%handoff-invalid
     (format nil "Handoff run-id must be NIL, a symbol, or non-empty string, got ~S." run-id)))
  (unless (%plist-p context)
    (%handoff-invalid (format nil "Handoff context must be a property list, got ~S." context)))
  (unless (%safe-data-p context)
    (%handoff-invalid "Handoff context must contain only safe Lisp data."))
  (unless (and (%proper-list-p artifacts) (every #'%safe-data-p artifacts))
    (%handoff-invalid
     (format nil "Handoff artifacts must be a proper list of safe data, got ~S." artifacts)))
  (when (and budget (not (typep budget 'orchestration-budget)))
    (%handoff-invalid
     (format nil "Handoff budget must be NIL or ORCHESTRATION-BUDGET, got ~S." budget)))
  (when (and delegation-context
             (not (typep delegation-context 'delegation-context)))
    (%handoff-invalid
     (format nil "Handoff delegation context must be NIL or DELEGATION-CONTEXT, got ~S."
             delegation-context)))
  (unless (or (null capability-grants)
              (and (%proper-list-p capability-grants)
                   (every (lambda (value) (and value (symbolp value)))
                          capability-grants)))
    (%handoff-invalid
     (format nil "Handoff capability grants must be a symbol list, got ~S."
             capability-grants)))
  (let ((effective-status (or status :requested)))
    (unless (member effective-status '(:requested :accepted :completed :failed
                                       :rejected :cancelled)
                    :test #'eq)
      (%handoff-invalid (format nil "Unknown handoff status ~S." effective-status)))
    (make-instance 'handoff-request
                   :id (or id (format nil "handoff-~A" (gensym "H-")))
                   :from-agent from-agent
                   :to-agent to-agent
                   :task task
                   :run-id run-id
                   :context (%copy-data context)
                   :artifacts (%copy-data artifacts)
                   :budget budget
                   :capability-grants (copy-list capability-grants)
                   :delegation-context delegation-context
                   :status effective-status
                   :reason reason
                   :result result
                   :metadata (%require-safe-data
                              metadata "Handoff metadata"
                              (lambda (reason)
                                (error 'invalid-handoff :reason reason)))
                   :created-at (or created-at (platform-monotonic-seconds))
                   :history (copy-tree history))))

(defun handoff-context (handoff)
  "Return a fresh copy of HANDOFF's context plist."
  (check-type handoff handoff-request)
  (%copy-data (%handoff-context handoff)))

(defun handoff-artifacts (handoff)
  "Return a fresh copy of HANDOFF's artifacts."
  (check-type handoff handoff-request)
  (%copy-data (%handoff-artifacts handoff)))

(defun handoff-capability-grants (handoff)
  "Return a fresh copy of HANDOFF's capability grants."
  (check-type handoff handoff-request)
  (copy-list (%handoff-capability-grants handoff)))

(defun handoff-metadata (handoff)
  "Return a fresh copy of HANDOFF's metadata plist."
  (check-type handoff handoff-request)
  (%copy-data (%handoff-metadata handoff)))

(defun handoff-history (handoff)
  "Return a fresh copy of HANDOFF's transition history."
  (check-type handoff handoff-request)
  (copy-tree (%handoff-history handoff)))

(defun handoff-transition-valid-p (from to)
  (not (null (member (list from to) +handoff-transitions+ :test #'equal))))

(defun handoff-request-transition (handoff status &key reason result metadata
                                                   target)
  "Transition HANDOFF to STATUS, recording history and optional durable event."
  (check-type handoff handoff-request)
  (let ((from (handoff-status handoff)))
    (unless (handoff-transition-valid-p from status)
      (error 'invalid-handoff-transition
             :id (handoff-id handoff) :from from :to status))
    (setf (handoff-status handoff) status)
  (unless (null reason)
    (setf (handoff-reason handoff) reason))
  (unless (null result)
    (setf (handoff-result handoff) result))
  (unless (null metadata)
    (setf (slot-value handoff 'metadata)
          (%require-safe-data metadata "Handoff metadata"
                              (lambda (reason)
                                (error 'invalid-handoff :reason reason)))))
  (setf (%handoff-history handoff)
        (append (%handoff-history handoff)
                (list (list :from from
                            :to status
                            :reason reason
                            :timestamp (platform-monotonic-seconds)))))
  (when target
    (%append-extension target :handoff
                       (list :action :transition
                             :handoff-id (handoff-id handoff)
                             :status status
                             :handoff (handoff-request-data handoff))
                       :source "handoff"
                       :flush t))
    handoff))

(defun accept-handoff (handoff &key target)
  "Accept HANDOFF (:REQUESTED -> :ACCEPTED)."
  (handoff-request-transition handoff :accepted :target target))

(defun complete-handoff (handoff &key result target)
  "Complete HANDOFF (:ACCEPTED -> :COMPLETED) with RESULT."
  (handoff-request-transition handoff :completed :result result :target target))

(defun reject-handoff (handoff &key reason target)
  "Reject HANDOFF (:REQUESTED -> :REJECTED) with REASON."
  (handoff-request-transition handoff :rejected :reason reason :target target))

(defun cancel-handoff (handoff &key reason target)
  "Cancel HANDOFF from :REQUESTED or :ACCEPTED."
  (handoff-request-transition handoff :cancelled :reason reason :target target))

(defun handoff-request-data (handoff)
  "Return a portable plist snapshot of HANDOFF."
  (check-type handoff handoff-request)
  (list :id (handoff-id handoff)
        :from-agent (handoff-from-agent handoff)
        :to-agent (handoff-to-agent handoff)
        :task (handoff-task handoff)
        :run-id (handoff-run-id handoff)
        :context (handoff-context handoff)
        :artifacts (handoff-artifacts handoff)
        :capability-grants (handoff-capability-grants handoff)
        :budget-id (and (handoff-budget handoff)
                        (budget-id (handoff-budget handoff)))
        :budget (and (handoff-budget handoff)
                     (budget-data (handoff-budget handoff)))
        :delegation-context (and (handoff-delegation-context handoff)
                                 (delegation-context-data
                                  (handoff-delegation-context handoff)))
        :status (handoff-status handoff)
        :reason (handoff-reason handoff)
        :result (%copy-data (handoff-result handoff))
        :metadata (handoff-metadata handoff)
        :created-at (handoff-created-at handoff)
        :history (handoff-history handoff)))

(defun request-handoff (registry from-agent to-agent-or-descriptor task
                        &key id context artifacts budget delegation-context
                             max-depth metadata required-capabilities
                             target message-router run-id
                             capability-grants parent-capabilities delegation-policy)
  "Create and record a handoff request routed to a registered agent descriptor.

TO-AGENT-OR-DESCRIPTOR is a descriptor or registered agent id. When
DELEGATION-CONTEXT is supplied, a child context is created (enforcing the parent
depth limit); otherwise a root context with MAX-DEPTH (default 2) is created.
Capability delegation intersects PARENT-CAPABILITIES, DELEGATION-POLICY, and the
target descriptor capabilities."
  (let* ((descriptor
           (cond
             ((typep to-agent-or-descriptor 'agent-descriptor)
              to-agent-or-descriptor)
             ((and to-agent-or-descriptor registry)
              (or (find-agent-descriptor registry to-agent-or-descriptor)
                  (error 'unknown-agent-descriptor :id to-agent-or-descriptor)))
             ((null registry)
              (error 'unknown-agent-descriptor :id to-agent-or-descriptor))
             (t
              (error 'unknown-agent-descriptor :id to-agent-or-descriptor))))
         (target-id (agent-descriptor-id descriptor))
         (target-capabilities (agent-descriptor-capabilities descriptor)))
    (when required-capabilities
      (unless (and (%proper-list-p required-capabilities)
                   (every (lambda (capability)
                            (member capability target-capabilities :test #'eq))
                          required-capabilities))
        (%handoff-invalid
         (format nil "Agent descriptor ~S lacks required capabilities ~S."
                 target-id required-capabilities))))
    (let* ((context-grants (and delegation-context
                                (getf (delegation-context-metadata delegation-context)
                                      :capability-grants)))
           (effective-parent (or parent-capabilities context-grants
                                 target-capabilities))
           (effective-grants
             (if (or capability-grants parent-capabilities
                     context-grants delegation-policy)
                 (effective-delegated-capabilities
                  effective-parent delegation-policy target-capabilities)
                 (copy-list target-capabilities)))
           (granted
             (if capability-grants
                 (check-capability-delegation capability-grants effective-parent
                                              delegation-policy target-capabilities
                                              :agent-id target-id)
                 effective-grants)))
      (when (and required-capabilities
                 (or parent-capabilities delegation-policy context-grants))
        (check-capability-delegation required-capabilities effective-parent
                                     delegation-policy target-capabilities
                                     :agent-id target-id))
      (when (and (getf metadata :tenant-id)
                 (getf context :tenant-id))
        (authorize-tenant-isolation (getf context :tenant-id)
                                    (getf metadata :tenant-id)))
      (let* ((effective-delegation
               (if delegation-context
                   (delegation-context-child
                    delegation-context
                    :id (or id (format nil "delegation-~A" (gensym "D-")))
                    :metadata (list :capability-grants (copy-list granted)))
                   (or (and max-depth
                            (make-delegation-context
                             :id (or id (format nil "delegation-~A" (gensym "D-")))
                             :max-depth max-depth
                             :metadata (list :capability-grants (copy-list granted))))
                       (make-delegation-context
                        :id (or id (format nil "delegation-~A" (gensym "D-")))
                        :max-depth 2
                        :metadata (list :capability-grants (copy-list granted))))))
             (effective-metadata
               (append (copy-list metadata)
                       (list :to-agent-version (agent-descriptor-version descriptor))))
             (handoff
               (make-handoff-request
                :id id
                :from-agent from-agent
                :to-agent target-id
                :task task
                :run-id run-id
                :context context
                :artifacts artifacts
                :budget budget
                :capability-grants granted
                :delegation-context effective-delegation
                :metadata effective-metadata)))
        (when target
          (%append-extension target :handoff
                             (list :action :requested
                                   :handoff-id (handoff-id handoff)
                                   :status :requested
                                   :handoff (handoff-request-data handoff))
                             :source "handoff"
                             :flush t))
        (when message-router
          (message-router-publish
           message-router
           (make-orchestration-message
            :sender from-agent
            :recipient target-id
            :kind :handoff
            :correlation-id (handoff-id handoff)
            :payload (list :handoff-id (handoff-id handoff)
                           :task task))))
        handoff))))

(defun agent-handoff (source-agent target-agent &key task context policy
                                                   registry artifacts budget
                                                   delegation-context max-depth
                                                   metadata required-capabilities
                                                   target message-router id run-id
                                                   capability-grants parent-capabilities
                                                   delegation-policy)
  "RFC-0011 handoff API around REQUEST-HANDOFF.

TASK defaults to the handoff task description string; POLICY is accepted as an
alias for DELEGATION-POLICY."
  (request-handoff registry source-agent target-agent
                   (or task "handoff")
                   :id id
                   :run-id run-id
                   :context (or context '())
                   :artifacts artifacts
                   :budget budget
                   :delegation-context delegation-context
                   :max-depth max-depth
                   :metadata metadata
                   :required-capabilities required-capabilities
                   :target target
                   :message-router message-router
                   :capability-grants capability-grants
                   :parent-capabilities parent-capabilities
                   :delegation-policy (or delegation-policy policy)))

(defun project-handoffs (target)
  "Project durable handoff snapshots from TARGET in first-seen order."
  (let ((by-id (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (%extension-events target :kind :handoff))
      (let* ((data (%copy-extension-data event))
             (snapshot (getf data :handoff))
             (id (or (getf data :handoff-id) (and snapshot (getf snapshot :id)))))
        (when id
          (unless (nth-value 1 (gethash id by-id))
            (setf order (append order (list id))))
          (when snapshot
            (setf (gethash id by-id) (%copy-data snapshot))))))
    (loop for id in order
          for snapshot = (gethash id by-id)
          when snapshot collect snapshot)))
