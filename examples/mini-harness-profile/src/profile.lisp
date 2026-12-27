(in-package #:mini-harness-profile)

(define-condition mini-harness-profile-error (harness-error)
  ((reason :initarg :reason
           :reader mini-harness-profile-error-reason))
  (:report (lambda (condition stream)
             (format stream "Mini-harness profile error: ~A"
                     (mini-harness-profile-error-reason condition))))
  (:documentation "Condition signaled by mini-harness-profile helpers."))

(defconstant +mini-harness-profile-id+ :mini-harness-profile
  "Profile id used by the profile-driven mini-harness example.")

(defconstant +hello-row-id+ :hello-row
  "Profile row id for the external hello plugin.")

(defun make-mini-profile (&key artifact-directory)
  "Create the profile-driven mini-harness profile.

ARTIFACT-DIRECTORY is required by the :provider/content-file row that replaces
the built-in in-memory content backend (:provider/content-memory)."
  (unless (and (stringp artifact-directory)
               (plusp (length artifact-directory)))
    (error 'mini-harness-profile-error
           :reason "ARTIFACT-DIRECTORY must be a non-empty directory string."))
  (make-profile
   :id +mini-harness-profile-id+
   :version "1.0.0"
   :description "Profile-driven mini-harness composing core bundles and external rows."
   :bundles '(:core-base :core-tools :core-model :core-observability)
   :plugins
   (list
    ;; External plugin row: configuration plus an explicit service binding.
    (list :id +hello-row-id+
          :plugin :hello
          :config (list :greeting "Hi"
                        :recipient "Mini Harness"
                        :punctuation "!")
          :service-binding :hello/greeting)
    ;; Disable a row that a selected bundle would otherwise activate.
    (list :id :core/observability
          :plugin :core/observability
          :disabled t)
    ;; Replace the in-memory content backend row with the file backend.
    (list :id :provider/content-memory
          :plugin :provider/content-file
          :replace t
          :config (list :directory artifact-directory)))
   :governance (list :trusted-plugins (list :hello))))

(defun make-profile-application (&key plugin-directory artifact-directory)
  "Build a composition manager, profile, composition, and host for the demo.

Returns a plist with :catalog :manager :profile :composition and :host."
  (unless (and (stringp plugin-directory)
               (plusp (length plugin-directory)))
    (error 'mini-harness-profile-error
           :reason "PLUGIN-DIRECTORY must be a non-empty directory string."))
  (let* ((catalog (make-plugin-catalog
                   :descriptors (discover-plugin-descriptors plugin-directory)))
         (manager (make-composition-manager :catalog catalog))
         (profile (make-mini-profile :artifact-directory artifact-directory))
         (composition (resolve-composition manager profile))
         (host (make-bootstrap-host
                :catalog catalog
                :composition-manager manager
                :active-composition composition)))
    (list :catalog catalog
          :manager manager
          :profile profile
          :composition composition
          :host host)))

(defun run-main-profile (&key plugin-directory artifact-directory)
  "Activate the profile-driven mini-harness and print composition evidence.

Returns a summary plist with plugin ids, hello greeting, content backend type,
and whether the disabled :core/observability row stayed unloaded."
  (let* ((application (make-profile-application
                       :plugin-directory plugin-directory
                       :artifact-directory artifact-directory))
         (manager (getf application :manager))
         (composition (getf application :composition))
         (host (getf application :host)))
    (unwind-protect
         (progn
           (activate-composition manager composition :host host :start t)
           (let* ((kernel (bootstrap-host-kernel host))
                  (context (bootstrap-host-context host))
                  (plugin-ids (mapcar #'plugin-id (kernel-plugins kernel)))
                  (hello (context-resolve-service
                          context ailh-plugin-hello:+greeting-service-id+))
                  (content-backend
                    (context-resolve-service context :content-store-backend))
                  (observability-loaded-p
                    (member :core/observability plugin-ids :test #'eq)))
             (unless hello
               (error 'mini-harness-profile-error
                      :reason "External hello plugin did not publish :hello/greeting."))
             (unless content-backend
               (error 'mini-harness-profile-error
                      :reason "Replaced content backend did not publish :content-store-backend."))
             (when observability-loaded-p
               (error 'mini-harness-profile-error
                      :reason "Disabled :core/observability row was activated."))
             (format t "profile id: ~S~%" (profile-id (getf application :profile)))
             (format t "plugins: ~D~%" (length plugin-ids))
             (format t "hello greeting: ~S~%"
                     (ailh-plugin-hello:greeting-message hello))
             (format t "content backend type: ~S~%" (type-of content-backend))
             (format t "disabled :core/observability loaded: ~S~%"
                     (not (null observability-loaded-p)))
             (format t "trusted plugins: ~S~%"
                     (getf (ailh-boot:composition-governance-policy composition)
                           :trusted-plugins))
             (list :plugin-count (length plugin-ids)
                   :plugin-ids plugin-ids
                   :greeting (ailh-plugin-hello:greeting-message hello)
                   :content-backend-type (type-of content-backend)
                   :observability-loaded-p (not (null observability-loaded-p)))))
      (bootstrap-shutdown host)
      (format t "main profile host state after shutdown: ~S~%"
              (bootstrap-host-state host)))))
