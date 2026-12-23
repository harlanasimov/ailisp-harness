(in-package #:ailh-skills)

;;; Skill model, registry, selection, and catalog conditions

(define-condition skill-error (harness-error)
  ()
  (:documentation "Base condition for skill model, registry, selection, and catalog errors."))

(define-condition invalid-skill (skill-error)
  ((reason :initarg :reason
           :reader invalid-skill-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill: ~A"
                     (invalid-skill-reason condition))))
  (:documentation "Signaled when a skill definition is malformed."))

(define-condition duplicate-skill (skill-error)
  ((skill-id :initarg :skill-id
             :reader duplicate-skill-id))
  (:report (lambda (condition stream)
             (format stream "A skill with id ~S is already registered."
                     (duplicate-skill-id condition))))
  (:documentation "Signaled when registering a skill id that already exists."))

(define-condition unknown-skill (skill-error)
  ((skill-id :initarg :skill-id
             :reader unknown-skill-id))
  (:report (lambda (condition stream)
             (format stream "No skill with id ~S is registered."
                     (unknown-skill-id condition))))
  (:documentation "Signaled when resolving a skill id that is not registered."))

(define-condition skill-registry-missing (skill-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No skill registry is available.")))
  (:documentation "Signaled when a skill registry is required but not available."))

(define-condition invalid-skill-descriptor (skill-error)
  ((reason :initarg :reason
           :reader invalid-skill-descriptor-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill descriptor: ~A"
                     (invalid-skill-descriptor-reason condition))))
  (:documentation "Signaled when a skill descriptor file is malformed."))

(define-condition skill-load-error (skill-error)
  ((pathname :initarg :pathname
             :reader skill-load-error-pathname)
   (reason :initarg :reason
           :reader skill-load-error-reason))
  (:report (lambda (condition stream)
             (format stream "Could not load skill from ~A: ~A"
                     (skill-load-error-pathname condition)
                     (skill-load-error-reason condition))))
  (:documentation "Signaled when a skill file cannot be read."))

(define-condition invalid-skill-selection (skill-error)
  ((reason :initarg :reason
           :reader invalid-skill-selection-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill selection request: ~A"
                     (invalid-skill-selection-reason condition))))
  (:documentation "Signaled when skill selection inputs are invalid."))


(define-condition skill-catalog-error (skill-error)
  ()
  (:documentation "Base condition for skill catalog and layer errors."))

(define-condition invalid-skill-layer (skill-catalog-error)
  ((reason :initarg :reason
           :reader invalid-skill-layer-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill layer: ~A"
                     (invalid-skill-layer-reason condition))))
  (:documentation "Signaled when a skill discovery layer is malformed."))


(define-condition invalid-skill-target (skill-error)
  ((reason :initarg :reason
           :reader invalid-skill-target-reason))
  (:report (lambda (condition stream)
             (format stream "Invalid skill event target: ~A"
                     (invalid-skill-target-reason condition))))
  (:documentation "Signaled when a skill helper receives an invalid event target."))
