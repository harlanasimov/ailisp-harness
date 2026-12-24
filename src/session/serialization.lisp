(in-package #:ailh-session)

(defconstant +session-format-version+ 1
  "Version marker for serialized session S-expressions.")

(defun %invalid-data (reason)
  (error 'invalid-session-data :reason reason))

(defun %data-plist-p (form)
  (and (%proper-list-p form) (evenp (length form))))

(defun %require-tag (form expected form-name)
  (unless (and (%proper-list-p form) (not (null form)) (eq (first form) expected))
    (%invalid-data
     (format nil "Expected a ~S form for ~A, got ~S." expected form-name form)))
  (let ((plist (rest form)))
    (unless (%data-plist-p plist)
      (%invalid-data
       (format nil "~A body must be a property list, got ~S." form-name plist)))
    plist))

;;; Encoding

(defun %encode-step (step)
  (cond
    ((typep step 'model-step)
     (list :model-step
           :index (agent-step-index step)
           :turn (agent-step-turn step)
           :status (agent-step-status step)
           :condition (encode-condition-data (agent-step-condition step))
           :request (encode-completion-request-data (model-step-request step))
           :response (encode-completion-response-data (model-step-response step))))
    ((typep step 'tool-step)
     (list :tool-step
           :index (agent-step-index step)
           :turn (agent-step-turn step)
           :status (agent-step-status step)
           :condition (encode-condition-data (agent-step-condition step))
           :tool-call (encode-tool-call-data (tool-step-tool-call step))
           :arguments (copy-list (tool-step-arguments step))
           :result (tool-step-result step)))
    (t
     (%invalid-data
      (format nil "Unsupported session step ~S." step)))))

(defun %encode-session-data (session)
  (list :ailisp-harness-session
        :version +session-format-version+
        :id (session-id session)
        :metadata (session-metadata session)
        :messages (mapcar #'encode-message-data (session-messages session))
        :steps (mapcar #'%encode-step (session-steps session))))

;;; Decoding

(defun %decode-step-index (plist)
  (let ((index (getf plist :index)))
    (unless (and (integerp index) (>= index 0))
      (%invalid-data (format nil "Step index must be a non-negative integer, got ~S." index)))
    index))

(defun %decode-step (form)
  (unless (and (%proper-list-p form) (not (null form)))
    (%invalid-data (format nil "Session step must be a non-empty list, got ~S." form)))
  (let ((step
          (case (first form)
            (:model-step
             (let* ((plist (%require-tag form :model-step "model step"))
                    (step (make-model-step
                           :turn (getf plist :turn)
                           :request (decode-completion-request-data
                                     (getf plist :request))
                           :response (decode-completion-response-data
                                      (getf plist :response))
                           :status (getf plist :status :ok)
                           :condition (decode-condition-data
                                       (getf plist :condition)))))
               (setf (agent-step-index step) (%decode-step-index plist))
               step))
            (:tool-step
             (let* ((plist (%require-tag form :tool-step "tool step"))
                    (step (make-tool-step
                           :turn (getf plist :turn)
                           :tool-call (decode-tool-call-data
                                       (getf plist :tool-call))
                           :arguments (getf plist :arguments nil)
                           :result (getf plist :result)
                           :status (getf plist :status :ok)
                           :condition (decode-condition-data
                                       (getf plist :condition)))))
               (setf (agent-step-index step) (%decode-step-index plist))
               step))
            (otherwise
             (%invalid-data (format nil "Unknown session step type ~S." (first form)))))))
    step))

(defun %decode-session-data (form)
  (handler-case
      (let ((plist (%require-tag form :ailisp-harness-session "session")))
        (unless (eql (getf plist :version) +session-format-version+)
          (%invalid-data
           (format nil "Unsupported session format version ~S (expected ~D)."
                   (getf plist :version) +session-format-version+)))
        (let ((messages-form (getf plist :messages))
              (steps-form (getf plist :steps)))
          (unless (%proper-list-p messages-form)
            (%invalid-data (format nil "Session :MESSAGES must be a list, got ~S."
                                   messages-form)))
          (unless (%proper-list-p steps-form)
            (%invalid-data (format nil "Session :STEPS must be a list, got ~S."
                                   steps-form)))
          (let ((metadata (getf plist :metadata)))
            (%validate-session-metadata-composition metadata)
            (make-session :id (getf plist :id)
                          :metadata metadata
                          :messages (mapcar #'decode-message-data messages-form)
                          :steps (mapcar #'%decode-step steps-form)))))
    (invalid-session-data (condition)
      (error condition))
    (error (condition)
      (%invalid-data
       (format nil "Could not decode session data: ~A" condition)))))
