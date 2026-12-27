(in-package #:ailh-boot)

(defparameter +service-contract-inventory-schema+
  :ailh-service-contract-inventory-v1)

(defparameter +service-contract-inventory-schema-version+ 1)

(defparameter +service-contract-common-events+
  '(:kernel/service-available
    :kernel/service-unavailable
    :kernel/service-rebound))

(defparameter +service-contract-lifecycle-event-types+
  '(:registered :resolved :initialized :activated
    :deactivating :stopped :unloaded :failed :activation-blocked))

(defun service-contract-inventory-data ()
  "Return a fresh copy of the canonical service contract inventory.

This is the single source of truth for docs/service-contracts.sexp and the
generated service-contract documentation. Provider plugins, contract versions,
protected metadata, and required-service declarations are validated against
the built-in core catalog, protected-service contracts, host-mode requirements,
and the reference plugin descriptors by the architecture tests and
scripts/contract-matrix.sh --check."
  (copy-tree
   (list :schema +service-contract-inventory-schema+
         :schema-version +service-contract-inventory-schema-version+
         :common-events (copy-list +service-contract-common-events+)
         :lifecycle-event-types
         (copy-list +service-contract-lifecycle-event-types+)
         :contracts
         (append +service-contract-inventory-part-1+
                 +service-contract-inventory-part-2+
                 +service-contract-inventory-part-3+))))
