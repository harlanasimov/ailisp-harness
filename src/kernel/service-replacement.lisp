(in-package #:ailh-kernel)

(defun %service-definition-dependency-declaration (definition dependency-id)
  (or (find dependency-id
            (%service-definition-required-dependency-declarations definition)
            :key (lambda (entry) (getf entry :id)) :test #'eq)
      (find dependency-id
            (%service-definition-optional-dependency-declarations definition)
            :key (lambda (entry) (getf entry :id)) :test #'eq)))

(defun %service-registry-definition-set (registry)
  "Return unique definitions visible in REGISTRY and its parent/child chain."
  (let ((seen (make-hash-table :test #'eq))
        (definitions '()))
    (flet ((collect (target)
             (with-lock ((%service-registry-lock target))
               (dolist (id (%service-registry-order target))
                 (let ((definition
                         (gethash id (%service-registry-definitions target))))
                   (when (and definition
                              (not (nth-value 1
                                              (gethash definition seen))))
                     (setf (gethash definition seen) t)
                     (push definition definitions)))))))
      (dolist (target (%service-registry-chain registry))
        (collect target))
      (dolist (target (%service-registry-descendants registry))
        (collect target)))
    (sort definitions #'string< :key (lambda (definition)
                                        (symbol-name
                                         (service-definition-id definition))))))

(defun service-registry-consumer-impact
    (registry id &key proposed-contract-version)
  "Return a deterministic consumer impact report for replacing service ID.

The report lists service definitions that declare ID as a required or
optional dependency, whether each consumer is compatible with
PROPOSED-CONTRACT-VERSION (default: current version), and incompatible
consumer entries."
  (check-type registry service-registry)
  (let* ((definition (service-registry-find registry id))
         (current-version
           (and definition (service-definition-contract-version definition)))
         (proposed (or proposed-contract-version current-version)))
    (unless definition
      (error 'unknown-service :service-id id))
    (let ((consumers '()))
      (dolist (consumer (%service-registry-definition-set registry))
        (unless (eq (service-definition-id consumer) id)
          (let* ((declaration
                   (%service-definition-dependency-declaration consumer id))
                 (required-declaration
                   (find id
                         (%service-definition-required-dependency-declarations
                          consumer)
                         :key (lambda (entry) (getf entry :id)) :test #'eq)))
            (when declaration
              (let ((compatible-p
                      (and proposed
                           (%service-dependency-constraint-p
                            proposed declaration))))
                (push (list :service-id (service-definition-id consumer)
                            :owner (service-definition-owner consumer)
                            :required-p (not (null required-declaration))
                            :active-p (service-definition-available-p consumer)
                            :constraint
                            (%service-dependency-constraint-description declaration)
                            :required-version
                            (%service-dependency-constraint-description declaration)
                            :compatible-p compatible-p)
                      consumers))))))
      (setf consumers (nreverse consumers))
      (let ((incompatible
              (remove-if-not (lambda (entry) (not (getf entry :compatible-p)))
                             consumers)))
        (list :service-id id
              :state (service-definition-state definition)
              :current-contract-version current-version
              :proposed-contract-version proposed
              :compatible-p (null incompatible)
              :consumer-count (length consumers)
              :consumers consumers
              :incompatible-consumers incompatible)))))

(defun service-registry-replace
    (registry id &key factory (value nil value-supplied-p)
                 (scope nil scope-supplied-p) (owner nil owner-supplied-p)
                 (dependencies nil dependencies-supplied-p)
                 (required-dependencies nil required-dependencies-supplied-p)
                 (optional-dependencies nil optional-dependencies-supplied-p)
                 (dependency-requirements nil dependency-requirements-supplied-p)
                 (inject nil inject-supplied-p)
                 (contract nil contract-supplied-p)
                 (interface nil interface-supplied-p)
                 (implementation nil implementation-supplied-p)
                 (version nil version-supplied-p)
                 (contract-version nil contract-version-supplied-p)
                 (configuration nil configuration-supplied-p)
                 (metadata nil metadata-supplied-p)
                 (allow-incompatible nil))
  "Transactionally replace service ID's implementation under the same ownership.

Validates the new contract version against the current version and active
service consumers, preserves the existing owner/metadata unless explicitly
supplied, clears cached singleton values, and notifies listeners with a
:REPLACED change. On validation failure the existing definition is unchanged."
  (check-type registry service-registry)
  (let* ((definition (%require-local-service-definition registry id))
         (old-version (service-definition-contract-version definition))
         (old-state (service-definition-state definition))
         (new-version
           (cond
             ((and version-supplied-p contract-version-supplied-p
                   (not (string= version contract-version)))
              (error 'invalid-service-definition
                     :reason (format nil "Conflicting service :VERSION ~S and :CONTRACT-VERSION ~S."
                                     version contract-version)))
             (version-supplied-p version)
             (contract-version-supplied-p contract-version)
             (t old-version))))
    (%validate-service-version new-version "Service contract version")
    (%service-registry-authorize registry :replace id
                                 :owner (or (and owner-supplied-p owner)
                                            (service-definition-owner definition))
                                 :reason "Service replacement.")
    (let* ((raw-factory factory)
           (new-factory (when raw-factory
                          (%normalize-service-factory raw-factory))))
      (when (and raw-factory (null new-factory))
        (error 'invalid-service-definition
               :reason (format nil "Service factory must be a function or fbound symbol, got ~S."
                               raw-factory)))
      (when (and new-factory value-supplied-p)
        (error 'invalid-service-definition
               :reason "Specify exactly one of :FACTORY or :VALUE for a replacement service."))
      (when (and (null new-factory) (not value-supplied-p))
        (error 'invalid-service-definition
               :reason "Service replacement requires :FACTORY or :VALUE."))
      (let* ((dependency-args-supplied-p
               (or dependencies-supplied-p required-dependencies-supplied-p
                   optional-dependencies-supplied-p
                   dependency-requirements-supplied-p))
             (requirements
               (when dependency-requirements-supplied-p
                 (%normalize-service-dependency-requirements
                  (or dependency-requirements '()))))
             (raw-required
               (if dependency-args-supplied-p
                   (append (or dependencies '())
                           (or required-dependencies '()))
                   nil))
             (raw-optional
               (if dependency-args-supplied-p
                   (copy-list (or optional-dependencies '()))
                   nil)))
        (dolist (req (mapcar (lambda (entry)
                               (let ((required-p (getf entry :required t))
                                     (copy (copy-tree entry)))
                                 (remf copy :required)
                                 (list required-p copy)))
                             requirements))
          (if (first req)
              (setf raw-required (append raw-required (list (second req))))
              (setf raw-optional (append raw-optional (list (second req))))))
        (multiple-value-bind (new-required-declarations
                              new-optional-declarations)
            (if dependency-args-supplied-p
                (%validate-service-dependencies raw-required raw-optional)
                (values
                 (copy-tree
                  (%service-definition-required-dependency-declarations definition))
                 (copy-tree
                  (%service-definition-optional-dependency-declarations definition))))
          (let* ((new-required-ids
                   (%dependency-declaration-ids new-required-declarations))
                 (new-optional-ids
                   (%dependency-declaration-ids new-optional-declarations))
                 (new-inject
                   (cond
                     (inject-supplied-p
                      (%normalize-service-inject
                       inject new-required-ids new-optional-ids))
                     (dependency-args-supplied-p
                      (%normalize-service-inject
                       nil new-required-ids new-optional-ids))
                     (t (copy-list (service-definition-inject definition))))))
            (let ((seen '()))
              (dolist (dep-id (append new-required-ids new-optional-ids))
                (when (member dep-id seen :test #'eq)
                  (error 'invalid-service-definition
                         :reason (format nil "Duplicate service dependency ~S." dep-id)))
                (push dep-id seen)))
            (let* ((new-scope
                     (if scope-supplied-p
                         (progn
                           (unless (member scope '(:singleton :transient) :test #'eq)
                             (error 'invalid-service-definition
                                    :reason (format nil "Service scope must be :SINGLETON or :TRANSIENT, got ~S."
                                                    scope)))
                           scope)
                         (service-definition-scope definition)))
                   (new-owner
                     (if owner-supplied-p owner
                         (service-definition-owner definition)))
                   (new-contract
                     (if contract-supplied-p
                         (%normalize-service-designator contract "Service contract")
                         (service-definition-contract definition)))
                   (new-interface
                     (if interface-supplied-p
                         (%normalize-service-designator interface "Service interface")
                         (service-definition-interface definition)))
                   (new-implementation
                     (if implementation-supplied-p
                         implementation
                         (if value-supplied-p value new-factory)))
                   (new-configuration
                     (if configuration-supplied-p
                         (%normalize-service-metadata-plist configuration
                                                           ":CONFIGURATION")
                         (service-definition-configuration definition)))
                   (new-metadata
                     (if metadata-supplied-p
                         (%normalize-service-metadata-plist metadata ":METADATA")
                         (service-definition-metadata definition))))
              (%validate-service-dependency-declarations
               registry id new-required-declarations new-optional-declarations
               :require-available nil)
              (let ((cycle
                      (%find-service-dependency-cycle-with-override
                       registry id new-required-declarations)))
                (when cycle
                  (error 'service-dependency-cycle :service-ids cycle)))
              (unless (or allow-incompatible
                          (service-contract-version-compatible-p
                           new-version old-version))
                (error 'service-replacement-incompatible
                       :service-id id
                       :current-contract-version old-version
                       :proposed-contract-version new-version
                       :incompatible-consumers nil
                       :reason
                       (format nil "Proposed version ~A is incompatible with current version ~A."
                               new-version old-version)))
              (let* ((impact
                       (service-registry-consumer-impact
                        registry id :proposed-contract-version new-version))
                     (incompatible (getf impact :incompatible-consumers)))
                (when (and incompatible (not allow-incompatible))
                  (error 'service-replacement-incompatible
                         :service-id id
                         :current-contract-version old-version
                         :proposed-contract-version new-version
                         :incompatible-consumers incompatible
                         :reason
                         (format nil "Replacement breaks ~D active consumer~:P."
                                 (length incompatible)))))
              (let ((old-owner (service-definition-owner definition)))
                (with-lock ((%service-definition-lock definition))
                  (setf (slot-value definition 'dependencies) new-required-ids
                        (slot-value definition 'required-dependency-declarations)
                        new-required-declarations
                        (slot-value definition 'optional-dependency-declarations)
                        new-optional-declarations
                        (slot-value definition 'inject) new-inject
                        (slot-value definition 'factory) new-factory
                        (slot-value definition 'value) value
                        (slot-value definition 'value-supplied-p) value-supplied-p
                        (slot-value definition 'scope) new-scope
                        (slot-value definition 'owner) new-owner
                        (slot-value definition 'contract) new-contract
                        (slot-value definition 'interface) new-interface
                        (slot-value definition 'implementation) new-implementation
                        (slot-value definition 'contract-version) new-version
                        (slot-value definition 'configuration) new-configuration
                        (slot-value definition 'metadata) new-metadata
                        (slot-value definition 'failure-condition) nil))
                (%service-registry-clear-cache registry)
                (%service-registry-notify-listeners
                 registry :replaced id definition
                 :previous-contract-version old-version
                 :previous-owner old-owner
                 :previous-state old-state)
                definition))))))))
