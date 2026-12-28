(in-package #:ailh-persistence)

(defclass persistence-service ()
  ((event-store :initarg :event-store :reader persistence-service-event-store)
   (checkpoint-store :initarg :checkpoint-store :reader persistence-service-checkpoint-store)
   (definition-store :initarg :definition-store :reader persistence-service-definition-store)
   (outbox :initarg :outbox :reader persistence-service-outbox)
   (inbox :initarg :inbox :reader persistence-service-inbox)
   (idempotency-store :initarg :idempotency-store
                      :reader persistence-service-idempotency-store)
   (reconciliation-service :initarg :reconciliation-service
                           :reader persistence-service-reconciliation-service)
   (state-repositories :initform (make-hash-table :test #'equal)
                       :reader %persistence-service-repositories)
   (state-order :initform '()
                :accessor %persistence-service-repository-order)
   (lock :initform (%thread-lock "persistence-service")
         :reader %persistence-service-lock))
  (:documentation "Persistence service bundling state repositories, event/checkpoint/definition stores, outbox/inbox, idempotency, and reconciliation."))

(defun make-persistence-service (&key
                                   (event-store (make-memory-event-store))
                                   (checkpoint-store (make-memory-checkpoint-store))
                                   (definition-store (make-memory-definition-snapshot-store))
                                   (outbox (make-memory-outbox-store))
                                   (inbox (make-memory-inbox-store))
                                   (idempotency-store (make-memory-idempotency-store))
                                   (reconciliation-service (make-reconciliation-service))
                                   (state-repository (make-memory-state-repository))
                                   state-repositories
                                   (service-class 'persistence-service)
                                   service-initargs)
  "Create a PERSISTENCE-SERVICE, defaulting all stores to in-memory implementations."
  (unless (typep event-store 'event-store)
    (%invalid-config "Persistence event-store must satisfy EVENT-STORE."))
  (unless (typep checkpoint-store 'checkpoint-store)
    (%invalid-config "Persistence checkpoint-store must satisfy CHECKPOINT-STORE."))
  (unless (typep definition-store 'definition-snapshot-store)
    (%invalid-config "Persistence definition-store must satisfy DEFINITION-SNAPSHOT-STORE."))
  (unless (typep outbox 'outbox-store)
    (%invalid-config "Persistence outbox must satisfy OUTBOX-STORE."))
  (unless (typep inbox 'inbox-store)
    (%invalid-config "Persistence inbox must satisfy INBOX-STORE."))
  (unless (typep idempotency-store 'idempotency-store)
    (%invalid-config "Persistence idempotency-store must satisfy IDEMPOTENCY-STORE."))
  (unless (typep reconciliation-service 'reconciliation-service)
    (%invalid-config "Persistence reconciliation-service must satisfy RECONCILIATION-SERVICE."))
  (unless (or (null state-repository) (typep state-repository 'state-repository))
    (%invalid-config "Persistence state-repository must be NIL or a STATE-REPOSITORY."))
  (unless (and (symbolp service-class) (subtypep service-class 'persistence-service))
    (%invalid-config (format nil "Persistence service-class must name a PERSISTENCE-SERVICE subclass, got ~S."
                             service-class)))
  (let ((service
          (apply #'make-instance service-class
                 :event-store event-store
                 :checkpoint-store checkpoint-store
                 :definition-store definition-store
                 :outbox outbox
                 :inbox inbox
                 :idempotency-store idempotency-store
                 :reconciliation-service reconciliation-service
                 service-initargs)))
    (when state-repository
      (register-state-repository service :default state-repository))
    (loop for (key repository) on state-repositories by #'cddr
          do (register-state-repository service key repository))
    service))

(defun register-state-repository (service key repository &key replace)
  "Register REPOSITORY under repository KEY in SERVICE and return REPOSITORY."
  (check-type service persistence-service)
  (check-type repository state-repository)
  (with-lock ((%persistence-service-lock service))
    (let ((existing (gethash key (%persistence-service-repositories service))))
      (when (and existing (not replace) (not (eq existing repository)))
        (%invalid-config (format nil "State repository ~S is already registered." key)))
      (unless existing
        (setf (%persistence-service-repository-order service)
              (append (%persistence-service-repository-order service) (list key))))
      (setf (gethash key (%persistence-service-repositories service)) repository)))
  repository)

(defun find-state-repository (service &optional (key :default))
  "Return the state repository registered under KEY in SERVICE, or NIL."
  (check-type service persistence-service)
  (with-lock ((%persistence-service-lock service))
    (values (gethash key (%persistence-service-repositories service)))))

(defun persistence-service-state-repository (service &optional (key :default))
  "Return the state repository under KEY or signal INVALID-PERSISTENCE-CONFIG."
  (or (find-state-repository service key)
      (%invalid-config (format nil "No state repository registered under ~S." key))))

(defmethod call-with-transaction ((service persistence-service)
                                  function &key isolation-level)
  (declare (ignore isolation-level))
  (with-lock ((%persistence-service-lock service))
    (funcall function)))

(defmethod find-incomplete-executions ((service persistence-service)
                                       &key owner kind
                                         (statuses +incomplete-execution-statuses+)
                                         limit)
  (let ((results '()))
    (with-lock ((%persistence-service-lock service))
      (dolist (key (%persistence-service-repository-order service))
        (let ((repository (gethash key (%persistence-service-repositories service))))
          (when repository
            (setf results
                  (append results
                          (find-incomplete-executions
                           repository :owner owner :kind kind :statuses statuses)))))))
    (if limit
        (subseq results 0 (min limit (length results)))
        results)))

;;; Internal raw restore hooks used for rollback in commit-state-transition

(defgeneric %repository-restore (repository id previous))

(defmethod %repository-restore ((repository memory-state-repository) id previous)
  (with-lock ((%state-repository-lock repository))
    (let* ((table (%state-repository-entities repository))
           (present-p (nth-value 1 (gethash id table))))
      (if previous
          (progn
            (unless present-p
              (setf (%state-repository-order repository)
                    (append (%state-repository-order repository) (list id))))
            (setf (gethash id table) previous))
          (when present-p
            (remhash id table)
            (setf (%state-repository-order repository)
                  (remove id (%state-repository-order repository) :test #'equal)))))))

(defmethod %repository-restore ((repository file-state-repository) id previous)
  (with-lock ((%file-state-repository-lock repository))
    (let ((path (%file-repository-path repository id)))
      (if previous
          (%atomic-write-sexp path (%entity-to-data previous))
          (when (probe-file path)
            (ailh-kernel:with-cleanup-errors-ignored
       (delete-file path)))))))

(defun commit-state-transition (service aggregate new-state event
                                &key repository-key expected-version
                                  outbox-destination)
  "Atomically persist NEW-STATE, append EVENT, and enqueue an outbox record.

Returns NEW-STATE, EVENT, and the outbox record (or NIL) as multiple values.
On failure after the state write the previous repository state is restored."
  (declare (ignore aggregate))
  (check-type service persistence-service)
  (unless (typep new-state 'persistent-entity)
    (%invalid-entity "commit-state-transition requires a PERSISTENT-ENTITY new state."))
  (unless (typep event 'persistent-event)
    (%invalid-event "commit-state-transition requires a PERSISTENT-EVENT."))
  (when outbox-destination
    (unless (or (%non-empty-string-p outbox-destination)
                (and (symbolp outbox-destination) outbox-destination))
      (%persistent-error 'outbox-error "Outbox destination must be a non-empty string or symbol.")))
  (let ((repository (persistence-service-state-repository service repository-key)))
    (call-with-transaction service
      (lambda ()
        (let* ((id (entity-id new-state))
               (previous (repository-get repository id))
               (event-store (persistence-service-event-store service))
               (outbox (persistence-service-outbox service))
               (written-p nil)
               (succeeded-p nil))
          (when (and expected-version previous
                     (not (eql expected-version (entity-version previous))))
            (error 'aggregate-version-mismatch
                   :id id :expected expected-version :actual (entity-version previous)))
          (when (and expected-version (null previous) (not (eql expected-version 1)))
            (error 'aggregate-version-mismatch
                   :id id :expected expected-version :actual 0))
          (unwind-protect
               (progn
                 (persist-state repository new-state :expected-version expected-version)
                 (setf written-p t)
                 (append-event event-store event)
                 (let ((outbox-record
                         (when outbox-destination
                           (enqueue-outbox outbox event outbox-destination))))
                   (setf succeeded-p t)
                   (values new-state event outbox-record)))
            (when (and written-p (not succeeded-p))
              (handler-case
                  (%repository-restore repository id previous)
                (error () nil)))))))))

(defun install-persistence-service (context service)
  "Install SERVICE as CONTEXT's :PERSISTENCE-SERVICE service and return SERVICE."
  (check-type context context)
  (check-type service persistence-service)
  (context-install-service context :persistence-service service)
  service)

(defun context-persistence-service (context)
  "Return the PERSISTENCE-SERVICE resolved for CONTEXT, or NIL when absent."
  (check-type context context)
  (multiple-value-bind (service found-p)
      (context-resolve-service context :persistence-service)
    (and found-p service)))
