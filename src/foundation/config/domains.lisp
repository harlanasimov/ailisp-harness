(in-package #:ailh-config)

;;; Default configuration schema registration and registry assembly

(defvar *default-config-domain-specs* '())
(defvar *default-config-registry-cache* nil)

(defun %default-config-spec-index (name)
  (position name *default-config-domain-specs*
            :key (lambda (spec) (getf spec :name))
            :test #'eq))

(defun %build-default-config-registry (specs)
  (let ((registry (make-config-schema-registry)))
    (dolist (spec specs)
      (register-config-domain registry
                              (getf spec :name)
                              :description (getf spec :description)
                              :fields (copy-tree (getf spec :fields))
                              :extends (copy-list (getf spec :extends))))
    registry))

(defun register-default-config-domain (name &key description fields extends)
  "Register or replace DOMAIN NAME in the canonical configuration schema.

Domain modules call this at load time to declare their schema fields,
defaults, normalizers, and validators. Foundation only assembles and resolves
the registered metadata; it does not own domain-specific configuration keys."
  (check-type name keyword)
  (unless (config-proper-list-p fields)
    (%schema-invalid 'invalid-config-domain :domain name
                     :reason "Configuration domain :FIELDS must be a proper list."))
  (let* ((spec (list :name name
                     :description description
                     :fields fields
                     :extends extends))
         (index (%default-config-spec-index name))
         (candidate (if index
                        (let ((copy (copy-list *default-config-domain-specs*)))
                          (setf (nth index copy) spec)
                          copy)
                        (append *default-config-domain-specs* (list spec))))
         (registry (%build-default-config-registry candidate)))
    (unless (config-schema-domain registry name)
      (%schema-invalid 'invalid-config-domain :domain name
                       :reason "Configuration domain registration failed."))
    (setf *default-config-domain-specs* candidate
          *default-config-registry-cache* registry)
    name))

(defun default-config-schema-registry ()
  "Return the canonical configuration schema registry for AILisp Harness.

The registry is assembled from modules' declared domain metadata and cached
until a domain is registered or replaced."
  (or *default-config-registry-cache*
      (let ((registry (%build-default-config-registry
                       *default-config-domain-specs*)))
        (setf *default-config-registry-cache* registry)
        registry)))

(defun config-schema-version ()
  "Return the configuration schema version string."
  +config-schema-version+)
