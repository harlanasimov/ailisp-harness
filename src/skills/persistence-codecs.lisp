(in-package #:ailh-skills)

;;; RFC-0022 skill/package persistence codecs

(defun skill-to-data (skill)
  "Return normalized persistence data for SKILL."
  (check-type skill skill)
  (list :id (skill-id skill)
        :name (skill-name skill)
        :description (skill-description skill)
        :instructions (skill-instructions skill)
        :keywords (skill-keywords skill)
        :metadata (skill-metadata skill)
        :version (skill-version skill)
        :status (skill-status skill)
        :status-reason (skill-status-reason skill)
        :categories (skill-categories skill)
        :tags (skill-tags skill)
        :input-schema (skill-input-schema skill)
        :output-schema (skill-output-schema skill)
        :tool-references (skill-tool-references skill)
        :workflow-references (skill-workflow-references skill)
        :dependencies (skill-dependencies skill)
        :requirements (skill-requirements skill)
        :constraints (skill-constraints skill)
        :quality-criteria (skill-quality-criteria skill)
        :failure-handling (skill-failure-handling skill)
        :security-requirements (skill-security-requirements skill)
        :package-id (skill-package-id skill)
        :package-version (skill-package-version skill)
        :content-hash (skill-content-hash skill)
        :provenance (skill-provenance skill)))

(defun skill-from-data (data)
  "Reconstruct a SKILL from SKILL-TO-DATA output."
  (unless (%proper-plist-p data)
    (error 'invalid-skill
           :reason "Skill data must be a property list."))
  (make-skill
   :id (getf data :id)
   :name (getf data :name)
   :description (or (getf data :description) "")
   :instructions (getf data :instructions)
   :keywords (getf data :keywords)
   :metadata (getf data :metadata)
   :version (or (getf data :version) "1.0.0")
   :status (or (getf data :status) :active)
   :status-reason (getf data :status-reason)
   :categories (getf data :categories)
   :tags (getf data :tags)
   :input-schema (getf data :input-schema)
   :output-schema (getf data :output-schema)
   :tool-references (getf data :tool-references)
   :workflow-references (getf data :workflow-references)
   :dependencies (getf data :dependencies)
   :requirements (getf data :requirements)
   :constraints (getf data :constraints)
   :quality-criteria (getf data :quality-criteria)
   :failure-handling (getf data :failure-handling)
   :security-requirements (getf data :security-requirements)
   :package-id (getf data :package-id)
   :package-version (getf data :package-version)
   :content-hash (getf data :content-hash)
   :provenance (getf data :provenance)))

(defparameter +skill-persistence-snapshot-sources+
  '("skill-definition"
    "skill-package-manifest"
    "skill-package"
    "package-installation"
    "capability-bundle"
    "capability-dependency-lock"
    "package-dependency-lock"))

(defun %skill-snapshot-encode (value)
  (cond ((typep value 'skill) (skill-to-data value))
        ((typep value 'skill-package-manifest) (package-manifest-data value))
        ((typep value 'skill-package) (skill-package-data value))
        ((typep value 'package-installation) (package-installation-data value))
        ((typep value 'capability-bundle) (capability-bundle-data value))
        ((typep value 'capability-dependency-lock)
         (capability-dependency-lock-data value))
        ((typep value 'package-dependency-lock)
         (package-dependency-lock-data value))
        ((%proper-plist-p value) (copy-tree value))
        (t (error 'invalid-skill-package
                  :reason (format nil "Unsupported skill snapshot value ~S."
                                  value)))))

(defun %skill-snapshot-decode (source data)
  (unless (%proper-plist-p data)
    (error 'invalid-skill-package
           :reason "Stored skill snapshot must be a property list."))
  (cond ((string= source "skill-definition") (skill-from-data data))
        ((string= source "skill-package-manifest")
         (package-manifest-from-data data))
        ((string= source "skill-package") (skill-package-from-data data))
        ((string= source "package-installation")
         (package-installation-from-data data))
        ((string= source "capability-bundle")
         (capability-bundle-from-data data))
        ((string= source "capability-dependency-lock")
         (capability-dependency-lock-from-data data))
        ((string= source "package-dependency-lock")
         (package-dependency-lock-from-data data))
        (t (error 'invalid-skill-package
                  :reason (format nil "Unknown skill snapshot source ~S."
                                  source)))))

(defun %skill-persistence-payload (payload)
  (if (%proper-plist-p payload)
      (copy-tree payload)
      (error 'invalid-skill-package
             :reason "Skill event payload must be a property list.")))

(defun register-skill-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register RFC-0022 skill/package snapshot and event codecs in REGISTRY."
  (dolist (source +skill-persistence-snapshot-sources+)
    (register-persistence-snapshot-codec
     registry
     :source-reference source
     :version 1
     :encoder #'%skill-snapshot-encode
     :decoder (lambda (data) (%skill-snapshot-decode source data))
     :owner :skills
     :metadata (list :category :domain-snapshot
                     :entity-kind source
                     :description (format nil "RFC-0022 skills snapshot ~A" source))
     :replace t))
  (dolist (event-type +skill-event-types+)
    (register-persistence-event-codec
     registry
     :type event-type
     :version 1
     :encoder #'%skill-persistence-payload
     :decoder #'%skill-persistence-payload
     :owner :skills
     :metadata (list :category :skill-package-event)
     :replace t))
  registry)

(register-skill-persistence-codecs (current-persistence-codec-registry))
