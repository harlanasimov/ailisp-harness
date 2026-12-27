(in-package #:ailh-kernel)

(defparameter +default-service-injection-contract-version+ "1.0"
  "Default contract version for a service injection declaration.")

(defun %service-injection-error (error-function control &rest arguments)
  (funcall error-function (apply #'format nil control arguments)))

(defun %service-injection-proper-list-p (value)
  (handler-case
      (and (listp value)
           (integerp (list-length value)))
    (error () nil)))

(defun %normalize-service-injection-list (value label error-function)
  "Normalize one required/optional service injection list.

Each entry is a service-id symbol or a property list (:ID SYMBOL
:CONTRACT-VERSION STRING), with :CONTRACT-VERSION defaulting to 1.0. Return a
list of normalized (:ID ... :CONTRACT-VERSION ...) property lists."
  (unless (or (null value) (%service-injection-proper-list-p value))
    (%service-injection-error
     error-function
     "~A service injections must be a list, got ~S." label value))
  (let ((normalized '())
        (seen '()))
    (dolist (entry value (nreverse normalized))
      (let ((entry-label (format nil "~A service injection" label)))
        (let ((plist
                (cond
                  ((and entry (symbolp entry))
                   (list :id entry))
                  ((and (%service-injection-proper-list-p entry)
                        (evenp (length entry))
                        (not (null entry)))
                   entry)
                  (t
                   (%service-injection-error
                    error-function
                    "~A ~S must be a service id symbol or property list."
                    entry-label entry)))))
          (let ((keys '()))
            (loop for (key nil) on plist by #'cddr
                  do (unless (member key '(:id :contract-version) :test #'eq)
                       (%service-injection-error
                        error-function
                        "Unknown key ~S in ~A ~S."
                        key entry-label plist))
                     (when (member key keys :test #'eq)
                       (%service-injection-error
                        error-function
                        "Duplicate key ~S in ~A ~S."
                        key entry-label plist))
                     (push key keys)))
          (let* ((id (getf plist :id))
                 (contract-version
                   (getf plist :contract-version
                         +default-service-injection-contract-version+)))
            (unless (and id (symbolp id))
              (%service-injection-error
               error-function
               "~A :ID must be a non-nil symbol, got ~S."
               entry-label id))
            (unless (stringp contract-version)
              (%service-injection-error
               error-function
               "~A :CONTRACT-VERSION must be a string, got ~S."
               entry-label contract-version))
            (handler-case
                (%validate-version-string contract-version)
              (invalid-version-string ()
                (%service-injection-error
                 error-function
                 "~A :CONTRACT-VERSION must be a dotted numeric string, got ~S."
                 entry-label contract-version)))
            (when (member id seen :test #'eq)
              (%service-injection-error
               error-function
               "Duplicate service injection ~S in ~A."
               id label))
            (push id seen)
            (push (list :id id
                        :contract-version contract-version)
                  normalized)))))))

(defun %plugin-provided-service-ids (service-contracts)
  "Return symbol service ids declared in SERVICE-CONTRACTS."
  (let ((ids '()))
    (dolist (contract service-contracts (nreverse ids))
      (when (and (%service-injection-proper-list-p contract)
                 (evenp (length contract)))
        (let ((id (getf contract :id)))
          (when (and id (symbolp id))
            (push id ids)))))))

(defun %service-injection-contract-version (entry)
  (or (getf entry :contract-version)
      +default-service-injection-contract-version+))

(defun %service-injection-available-p (registry entry)
  "Return true when ENTRY's service is registered with a compatible contract."
  (let* ((service-id (getf entry :id))
         (required-version (%service-injection-contract-version entry))
         (definition (service-registry-find registry service-id)))
    (and definition
         (service-definition-available-p definition)
         (service-contract-version-compatible-p
          (service-definition-contract-version definition)
          required-version))))

(defun %missing-service-injections (registry entries)
  "Return the subset of ENTRIES not satisfied by REGISTRY."
  (remove-if (lambda (entry)
               (%service-injection-available-p registry entry))
             entries))

(defun %normalize-plugin-service-injections
    (required optional provided-services error-function)
  "Validate and normalize required/optional service injection declarations.

Reject duplicate service ids within a list, a service declared as both
required and optional, malformed entries/keys/versions, and service ids that
the plugin itself declares in :SERVICE-CONTRACTS."
  (let ((required-normalized
          (%normalize-service-injection-list required "Required" error-function))
        (optional-normalized
          (%normalize-service-injection-list optional "Optional" error-function)))
    (let ((required-ids (mapcar (lambda (entry) (getf entry :id))
                                required-normalized)))
      (dolist (entry optional-normalized)
        (let ((id (getf entry :id)))
          (when (member id required-ids :test #'eq)
            (%service-injection-error
             error-function
             "Service ~S cannot be both required and optional." id)))))
    (dolist (entry (append required-normalized optional-normalized))
      (let ((id (getf entry :id)))
        (when (member id provided-services :test #'eq)
          (%service-injection-error
           error-function
           "Service ~S is declared in :SERVICE-CONTRACTS and cannot also be injected."
           id))))
    (values required-normalized optional-normalized)))

(defgeneric service-handles-registry-changed (kernel change)
  (:documentation "Update cached SERVICE-HANDLE state after a kernel service registry change.")
  (:method ((kernel t) change)
    (declare (ignore kernel change))
    nil))
