(in-package #:ailh-skills)

;;; RFC-0022 event contracts for skills, tools, bundles, and packages

(defparameter +skill-event-types+
  '(:skill/registered
    :skill/activated
    :skill/deactivated
    :skill/deprecated
    :skill/selected
    :skill/loaded
    :skill/rejected
    :skill/revoked
    :skill/discovery-completed
    :skill/context-built
    :skill/package-installed
    :skill/package-activated
    :skill/package-updated
    :skill/package-removed
    :skill/package-revoked
    :package/discovered
    :package/downloaded
    :package/verified
    :package/installed
    :package/activated
    :package/updated
    :package/uninstalled
    :package/revoked
    :tool/discovery-completed
    :tool/provider-registered
    :tool/provider-bound
    :tool/provider-unbound
    :capability/selection-completed
    :capability-bundle/created
    :capability-bundle/activated)
  "RFC-0022 skill, tool discovery, capability bundle, and package event types.")

(defparameter +skill-event-payload-schema+
  '(:plist :allow-unknown-p t
    :fields ((:skill-id :any :required-p nil)
             (:skill-id-version :any :required-p nil)
             (:version :any :required-p nil)
             (:status :any :required-p nil)
             (:reason :any :required-p nil)
             (:score :any :required-p nil)
             (:source :any :required-p nil)
             (:content-hash :any :required-p nil)
             (:manifest-hash :any :required-p nil)
             (:trust-level :any :required-p nil)
             (:package-id :any :required-p nil)
             (:installation-id :any :required-p nil)
             (:publisher-id :any :required-p nil)
             (:tool-id :any :required-p nil)
             (:provider-id :any :required-p nil)
             (:bundle-id :any :required-p nil)
             (:candidates :any :required-p nil)
             (:metadata :any :required-p nil)))
  "Permissive payload schema for RFC-0022 domain events.")

(defun register-skill-event-contracts
    (&optional (registry (current-event-catalog)))
  "Register RFC-0022 skill, tool discovery, bundle, and package event contracts."
  (dolist (event-type +skill-event-types+)
    (register-event-type
     registry
     :type event-type
     :version 1
     :dispatch-mode :emit
     :payload-schema +skill-event-payload-schema+
     :metadata (list :category :skill-tool-package-event
                     :owner :skills)
     :replace t))
  registry)

(register-skill-event-contracts (current-event-catalog))
