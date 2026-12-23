;;; ailisp-harness-test.el --- ERT tests for AILisp Harness Emacs interface -*- lexical-binding: t; -*-

;;; Commentary:
;; Deterministic tests for the Elisp inspection buffers using an injected
;; evaluation function instead of requiring a live SLY/SLIME connection.

;;; Code:

(require 'ert)
(require 'ailisp-harness)

(defun ailisp-harness-test-find-request (requests method)
  (let ((found nil))
    (dolist (request requests found)
      (when (and (not found) (eq (plist-get request :method) method))
        (setq found request)))))

(defun ailisp-harness-test-eval-method (form)
  "Return the protocol method keyword encoded in fallback eval FORM."
  (when (and (consp form)
             (eq (car form) 'ailh-protocols:protocol-control-default-call))
    (cadr (cadr form))))

(defun ailisp-harness-test-eval-params (form)
  "Return the protocol params plist encoded in fallback eval FORM."
  (let ((params (caddr form)))
    (if (and (consp params) (eq (car params) 'quote))
        (cadr params)
      params)))

(ert-deftest ailisp-harness-kernel-buffer-and-refresh ()
  (let (seen)
    (let ((ailisp-harness-eval-function
           (lambda (form)
             (push form seen)
             (list :ok t :result "KERNEL BODY\n"))))
      (unwind-protect
          (save-window-excursion
            (let ((buffer (ailisp-harness-kernel)))
              (should (buffer-live-p buffer))
              (with-current-buffer buffer
                (should (string= "KERNEL BODY\n" (buffer-string)))
                (should (derived-mode-p 'ailisp-harness-mode))
                (should buffer-read-only)
                (should-error (insert "blocked") :type 'buffer-read-only)
                (let ((inhibit-read-only t))
                  (erase-buffer)
                  (insert "stale"))
                (ailisp-harness--revert)
                (should (string= "KERNEL BODY\n" (buffer-string)))
                (should (eq 'ailh-protocols:protocol-control-default-call
                            (car (car seen))))
                (should (eq :inspect/kernel
                            (ailisp-harness-test-eval-method (car seen))))
                (should (null (ailisp-harness-test-eval-params (car seen)))))))
        (when (get-buffer "*ailisp-harness-kernel*")
          (kill-buffer "*ailisp-harness-kernel*"))))))

(ert-deftest ailisp-harness-commands-evaluate-expected-forms ()
  (let (seen)
    (let ((ailisp-harness-eval-function
           (lambda (form)
             (push form seen)
             (pcase (ailisp-harness-test-eval-method form)
               (:session/list
                (list :ok t :result (list (list :id "s1" :event-count 2))))
               (:session/get
                (list :ok t :result (list :id "s1" :messages nil)))
               (_
                (list :ok t :result "OUTPUT\n"))))))
      (unwind-protect
          (save-window-excursion
            (ailisp-harness-plugins)
            (ailisp-harness-sessions)
            (ailisp-harness-agents)
            (ailisp-harness-session "s1")
            (let ((buffer (ailisp-harness-session "")))
              (with-current-buffer buffer
                (should (string-match-p "s1" (buffer-string)))))
            (ailisp-harness-agent-trace "a1")
            (ailisp-harness-agent-trace "")
            (let ((forms (nreverse seen))
                  (methods '(:inspect/plugins :session/list :inspect/agents
                             :session/get :session/list :session/get
                             :inspect/agent-trace :inspect/agent-trace)))
              (should (equal methods
                             (mapcar #'ailisp-harness-test-eval-method forms)))
              (let ((all-protocol t))
                (dolist (form forms)
                  (unless (eq 'ailh-protocols:protocol-control-default-call
                              (car form))
                    (setq all-protocol nil)))
                (should all-protocol))
              (should (equal '(:id "s1")
                             (ailisp-harness-test-eval-params (nth 3 forms))))
              (should (equal '(:id "s1")
                             (ailisp-harness-test-eval-params (nth 5 forms))))
              (should (equal '(:agent-id "a1")
                             (ailisp-harness-test-eval-params (nth 6 forms))))
              (should (equal '(:agent-id nil)
                             (ailisp-harness-test-eval-params (nth 7 forms))))))
        (dolist (name '("*ailisp-harness-plugins*"
                        "*ailisp-harness-sessions*"
                        "*ailisp-harness-agents*"
                        "*ailisp-harness-session*"
                        "*ailisp-harness-agent-trace*"))
          (when (get-buffer name)
            (kill-buffer name)))))))

(ert-deftest ailisp-harness-buffer-coerces-non-string-eval-result ()
  (let ((ailisp-harness-eval-function (lambda (_form) (list :ok t :result 42))))
    (unwind-protect
        (save-window-excursion
          (let ((buffer (ailisp-harness-kernel)))
            (with-current-buffer buffer
              (should (string= "42" (buffer-string))))))
      (when (get-buffer "*ailisp-harness-kernel*")
        (kill-buffer "*ailisp-harness-kernel*")))))

(ert-deftest ailisp-harness-protocol-error-response-is-user-error ()
  (let ((ailisp-harness-eval-function
         (lambda (_form)
           (list :ok nil
                 :error (list :code :no-host :message "no host")))))
    (should-error (ailisp-harness--protocol-request :snapshot nil)
                  :type 'user-error)))

(ert-deftest ailisp-harness-protocol-snapshot-events-and-cursor ()
  (let (requests (follow-count 0))
    (let ((ailisp-harness-protocol-transport-function
           (lambda (request)
             (push request requests)
             (pcase (plist-get request :method)
               (:snapshot
                (list :ok t :result
                      (list :protocol-version 1 :cursor 2
                            :kernels nil :agents nil :sessions nil
                            :approvals nil :questions nil)))
               (:follow
                (setq follow-count (1+ follow-count))
                (if (= follow-count 1)
                    (list :ok t :result
                          (list :cursor 2 :latest-cursor 3 :more-p nil
                                :events
                                (list (list :sequence 1 :type :session.created
                                            :data '(:id "s1"))
                                      (list :sequence 2 :type :run.finished
                                            :data '(:status :completed)))))
                  (list :ok t :result
                        (list :cursor 3 :latest-cursor 3 :more-p nil
                              :events
                              (list (list :sequence 3 :type :run.started
                                          :data '(:run-id "run-1")))))))))))
      (unwind-protect
          (save-window-excursion
            (let ((snapshot-buffer (ailisp-harness-snapshot)))
              (with-current-buffer snapshot-buffer
                (should (string-match-p "Cursor: 2" (buffer-string)))
                (should (= 2 ailisp-harness--snapshot-cursor)))
              (should (eq :snapshot (plist-get (car requests) :method)))
              (let ((events-buffer (ailisp-harness-events 0)))
                (with-current-buffer events-buffer
                  (should (string-match-p "#1 :session.created" (buffer-string)))
                  (should (string-match-p "#2 :run.finished" (buffer-string)))
                  (should (= 2 ailisp-harness--events-cursor))
                  (ailisp-harness-follow-events)
                  (should (string-match-p "#3 :run.started" (buffer-string)))
                  (should (= 1 (how-many "#1 " (point-min) (point-max))))
                  (should (= 3 ailisp-harness--events-cursor))))))
        (dolist (name '("*ailisp-harness-snapshot*" "*ailisp-harness-events*"))
          (when (get-buffer name) (kill-buffer name)))))))

(ert-deftest ailisp-harness-protocol-backed-inspection-commands ()
  (let (requests)
    (let ((ailisp-harness-protocol-transport-function
           (lambda (request)
             (push request requests)
             (pcase (plist-get request :method)
               (:inspect/kernel
                (list :ok t :result '(:id "kernel-main" :state :running)))
               (:session/list
                (list :ok t :result (list '(:id "s1" :event-count 2))))
               (:session/get
                (list :ok t :result (list :id "s1" :messages nil)))
               (_ (list :ok nil :error '(:code :unknown-method
                                          :message "unexpected")))))))
      (unwind-protect
          (save-window-excursion
            (let ((buffer (ailisp-harness-kernel)))
              (with-current-buffer buffer
                (should (string-match-p "kernel-main" (buffer-string)))))
            (let ((buffer (ailisp-harness-sessions)))
              (with-current-buffer buffer
                (should (string-match-p "s1" (buffer-string)))))
            (let ((buffer (ailisp-harness-session "s1")))
              (with-current-buffer buffer
                (should (string-match-p "s1" (buffer-string)))))
            (should (member :inspect/kernel
                            (mapcar (lambda (request)
                                      (plist-get request :method))
                                    requests)))
            (let ((session-request
                   (ailisp-harness-test-find-request requests :session/get)))
              (should session-request)
              (should (equal '(:id "s1")
                             (plist-get session-request :params)))))
        (dolist (name '("*ailisp-harness-kernel*" "*ailisp-harness-sessions*"
                        "*ailisp-harness-session*"))
          (when (get-buffer name) (kill-buffer name)))))))

(ert-deftest ailisp-harness-approval-prompts-and-buffer ()
  (let (requests (pending t))
    (let ((ailisp-harness-protocol-transport-function
           (lambda (request)
             (push request requests)
             (pcase (plist-get request :method)
               (:approval/list
                (list :ok t :result
                      (if pending
                          (list '(:request-id "approval-1"
                                  :status :pending
                                  :tool-id :secure
                                  :arguments (:text "hi")
                                  :reason nil))
                        nil)))
               (:approval/decide
                (setq pending nil)
                (list :ok t :result
                      '(:request-id "approval-1"
                        :status :approved
                        :approved-p t
                        :reason "Approved from Emacs.")))
               (_ (list :ok nil :error '(:code :unknown-method
                                          :message "unexpected")))))))
      (unwind-protect
          (save-window-excursion
            (let ((buffer (ailisp-harness-approvals)))
              (with-current-buffer buffer
                (should (derived-mode-p 'ailisp-harness-approval-mode))
                (should buffer-read-only)
                (should (string-match-p "approval-1" (buffer-string)))
                (should (string-match-p ":secure" (buffer-string)))))
            (let ((ailisp-harness-read-approval-function (lambda (_approval) t)))
              (let ((decisions (ailisp-harness-prompt-pending-approvals)))
                (should (= 1 (length decisions)))
                (should (eq t (plist-get (car decisions) :approved-p)))))
            (let ((decision-request
                   (ailisp-harness-test-find-request requests :approval/decide)))
              (should decision-request)
              (should (equal "approval-1"
                             (plist-get (plist-get decision-request :params)
                                        :request-id)))
              (should (eq t (plist-get (plist-get decision-request :params)
                                       :approved))))
            (let ((buffer (get-buffer "*ailisp-harness-approvals*")))
              (with-current-buffer buffer
                (should-not (string-match-p "approval-1" (buffer-string))))))
        (when (get-buffer "*ailisp-harness-approvals*")
          (kill-buffer "*ailisp-harness-approvals*"))))))

(provide 'ailisp-harness-test)

;;; ailisp-harness-test.el ends here
