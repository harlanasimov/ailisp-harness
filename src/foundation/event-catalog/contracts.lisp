(in-package #:ailh-event-catalog)

(defun event-descriptor-data (descriptor)
  "Return a detached deterministic plist describing DESCRIPTOR."
  (check-type descriptor event-descriptor)
  (let ((metadata (copy-list (event-descriptor-metadata descriptor))))
    (list :type (event-descriptor-type descriptor)
          :version (event-descriptor-version descriptor)
          :class-name (event-descriptor-class-name descriptor)
          :owner (getf metadata :owner)
          :category (getf metadata :category)
          :key-event-p (event-descriptor-key-event-p descriptor)
          :dispatch-mode (event-descriptor-dispatch-mode descriptor)
          :payload-schema (event-descriptor-payload-schema descriptor)
          :payload-schema-p (not (null (event-descriptor-payload-schema descriptor)))
          :encoder-p (not (null (event-descriptor-encoder descriptor)))
          :decoder-p (not (null (event-descriptor-decoder descriptor)))
          :upcasters (mapcar #'car (event-descriptor-upcasters descriptor))
          :metadata metadata)))

(defun %event-contract-issue (code type &rest details)
  (append (list :code code :type type) details))

(defun %event-descriptor-contract-issues (descriptor)
  (let* ((type (event-descriptor-type descriptor))
         (metadata (event-descriptor-metadata descriptor))
         (key-event-p (event-descriptor-key-event-p descriptor))
         (dispatch-mode (event-descriptor-dispatch-mode descriptor))
         (payload-schema (event-descriptor-payload-schema descriptor))
         (category (getf metadata :category))
         (owner (getf metadata :owner))
         (issues '()))
    (when payload-schema
      (handler-case
          (validate-event-payload-schema-spec payload-schema type)
        (event-catalog-error (condition)
          (push (%event-contract-issue :invalid-payload-schema type
                                       :message (princ-to-string condition))
                issues))))
    (when key-event-p
      (unless (eq category :session-event)
        (unless dispatch-mode
          (push (%event-contract-issue :missing-dispatch-mode type
                                       :message "Key dispatch event descriptor must declare :DISPATCH-MODE.")
                issues))
        (when (and dispatch-mode
                   (not (event-dispatch-mode-p dispatch-mode)))
          (push (%event-contract-issue :invalid-dispatch-mode type
                                       :dispatch-mode dispatch-mode
                                       :message "Key event descriptor dispatch mode is not supported.")
                issues)))
      (unless payload-schema
        (push (%event-contract-issue :missing-payload-schema type
                                     :message "Key event descriptor must declare :PAYLOAD-SCHEMA.")
              issues))
      (unless (and owner (symbolp owner))
        (push (%event-contract-issue :missing-owner type
                                     :message "Key event descriptor must declare :OWNER metadata.")
              issues))
      (unless (and category (symbolp category))
        (push (%event-contract-issue :missing-category type
                                     :message "Key event descriptor must declare :CATEGORY metadata.")
              issues))
      (when (and (eq category :session-event)
                 (or (null (event-descriptor-encoder descriptor))
                     (null (event-descriptor-decoder descriptor))))
        (push (%event-contract-issue :missing-codec type
                                     :message "Key session event descriptor must declare encoder and decoder.")
              issues)))
    (nreverse issues)))

(defun event-catalog-contract-report (registry)
  "Return a deterministic contract report generated from REGISTRY descriptors.

The report includes :OK, :SUMMARY, :DISPATCH-MODES, :ISSUES, and :DESCRIPTORS.
Key events (:KEY-EVENT-P metadata) are checked for payload schema, dispatch
mode, owner/category metadata, and session codec presence."
  (%event-contract-registry-for-descriptors registry)
  (let* ((types (event-catalog-types registry))
         (descriptors (mapcar (lambda (type)
                                (find-event-descriptor registry type))
                              types))
         (data (mapcar #'event-descriptor-data descriptors))
         (issues (sort (loop for descriptor in descriptors
                             append (%event-descriptor-contract-issues descriptor))
                       (lambda (left right)
                         (let ((left-key (format nil "~A/~A"
                                                 (getf left :type)
                                                 (getf left :code)))
                               (right-key (format nil "~A/~A"
                                                  (getf right :type)
                                                  (getf right :code))))
                           (string< left-key right-key)))))
         (key-events (remove-if-not (lambda (entry) (getf entry :key-event-p))
                                    data))
         (schema-count (count-if (lambda (entry)
                                   (getf entry :payload-schema-p))
                                 data))
         (modes (sort (remove-duplicates
                       (remove nil
                               (mapcar (lambda (entry)
                                         (getf entry :dispatch-mode))
                                       data))
                       :test #'eq)
                      #'string< :key #'symbol-name)))
    (list :ok (null issues)
          :summary (list :descriptors (length data)
                         :key-events (length key-events)
                         :schema-descriptors schema-count
                         :codec-descriptors
                         (count-if (lambda (entry)
                                     (and (getf entry :encoder-p)
                                          (getf entry :decoder-p)))
                                   data)
                         :issue-count (length issues))
          :dispatch-modes modes
          :issues issues
          :key-events (mapcar (lambda (entry)
                                (list :type (getf entry :type)
                                      :version (getf entry :version)
                                      :category (getf entry :category)
                                      :owner (getf entry :owner)
                                      :dispatch-mode (getf entry :dispatch-mode)
                                      :payload-schema (getf entry :payload-schema)
                                      :encoder-p (getf entry :encoder-p)
                                      :decoder-p (getf entry :decoder-p)))
                              key-events)
          :descriptors data)))

(defun event-catalog-diagnostics (registry)
  "Return generated diagnostics for REGISTRY as an EVENT-CATALOG-CONTRACT-REPORT."
  (event-catalog-contract-report registry))
