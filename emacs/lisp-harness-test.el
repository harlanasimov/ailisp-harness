;;; lisp-harness-test.el --- ERT tests for Lisp Harness Emacs interface -*- lexical-binding: t; -*-

;;; Commentary:
;; Deterministic tests for the Elisp inspection buffers using an injected
;; evaluation function instead of requiring a live SLY/SLIME connection.

;;; Code:

(require 'ert)
(require 'lisp-harness)

(defun lisp-harness-test-find-request (requests method)
  (let ((found nil))
    (dolist (request requests found)
      (when (and (not found) (eq (plist-get request :method) method))
        (setq found request)))))

(ert-deftest lisp-harness-kernel-buffer-and-refresh ()
  (let (seen)
    (let ((lisp-harness-eval-function
           (lambda (form)
             (push form seen)
             "KERNEL BODY\n")))
      (unwind-protect
          (save-window-excursion
            (let ((buffer (lisp-harness-kernel)))
              (should (buffer-live-p buffer))
              (with-current-buffer buffer
                (should (string= "KERNEL BODY\n" (buffer-string)))
                (should (derived-mode-p 'lisp-harness-mode))
                (should buffer-read-only)
                (should-error (insert "blocked") :type 'buffer-read-only)
                (let ((inhibit-read-only t))
                  (erase-buffer)
                  (insert "stale"))
                (lisp-harness--revert)
                (should (string= "KERNEL BODY\n" (buffer-string)))
                (should (equal (car seen)
                               '(lisp-harness.control:render-kernel))))))
        (when (get-buffer "*lisp-harness-kernel*")
          (kill-buffer "*lisp-harness-kernel*"))))))

(ert-deftest lisp-harness-commands-evaluate-expected-forms ()
  (let (seen)
    (let ((lisp-harness-eval-function
           (lambda (form)
             (push form seen)
             "OUTPUT\n")))
      (unwind-protect
          (save-window-excursion
            (lisp-harness-plugins)
            (should (equal (car seen)
                           '(lisp-harness.control:render-plugins)))
            (lisp-harness-sessions)
            (should (equal (car seen)
                           '(lisp-harness.control:render-sessions)))
            (lisp-harness-agents)
            (should (equal (car seen)
                           '(lisp-harness.control:render-agents)))
            (lisp-harness-session "s1")
            (should (equal (car seen)
                           '(lisp-harness.control:render-session "s1")))
            (lisp-harness-session "")
            (should (equal (car seen)
                           '(lisp-harness.control:render-session nil)))
            (lisp-harness-agent-trace "a1")
            (should (equal (car seen)
                           '(lisp-harness.control:render-agent-trace "a1")))
            (lisp-harness-agent-trace "")
            (should (equal (car seen)
                           '(lisp-harness.control:render-agent-trace nil))))
        (dolist (name '("*lisp-harness-plugins*"
                        "*lisp-harness-sessions*"
                        "*lisp-harness-agents*"
                        "*lisp-harness-session*"
                        "*lisp-harness-agent-trace*"))
          (when (get-buffer name)
            (kill-buffer name)))))))

(ert-deftest lisp-harness-buffer-coerces-non-string-eval-result ()
  (let ((lisp-harness-eval-function (lambda (_form) 42)))
    (unwind-protect
        (save-window-excursion
          (let ((buffer (lisp-harness--display "*lisp-harness-test-coerce*"
                                               '(ignored))))
            (with-current-buffer buffer
              (should (string= "42" (buffer-string))))))
      (when (get-buffer "*lisp-harness-test-coerce*")
        (kill-buffer "*lisp-harness-test-coerce*")))))

(provide 'lisp-harness-test)

;;; lisp-harness-test.el ends here

(ert-deftest lisp-harness-protocol-snapshot-events-and-cursor ()
  (let (requests (follow-count 0))
    (let ((lisp-harness-protocol-transport-function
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
            (let ((snapshot-buffer (lisp-harness-snapshot)))
              (with-current-buffer snapshot-buffer
                (should (string-match-p "Cursor: 2" (buffer-string)))
                (should (= 2 lisp-harness--snapshot-cursor)))
              (should (eq :snapshot (plist-get (car requests) :method)))
              (let ((events-buffer (lisp-harness-events 0)))
                (with-current-buffer events-buffer
                  (should (string-match-p "#1 :session.created" (buffer-string)))
                  (should (string-match-p "#2 :run.finished" (buffer-string)))
                  (should (= 2 lisp-harness--events-cursor))
                  (lisp-harness-follow-events)
                  (should (string-match-p "#3 :run.started" (buffer-string)))
                  (should (= 1 (how-many "#1 " (point-min) (point-max))))
                  (should (= 3 lisp-harness--events-cursor))))))
        (dolist (name '("*lisp-harness-snapshot*" "*lisp-harness-events*"))
          (when (get-buffer name) (kill-buffer name)))))))

(ert-deftest lisp-harness-protocol-backed-inspection-commands ()
  (let (requests)
    (let ((lisp-harness-protocol-transport-function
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
            (let ((buffer (lisp-harness-kernel)))
              (with-current-buffer buffer
                (should (string-match-p "kernel-main" (buffer-string)))))
            (let ((buffer (lisp-harness-sessions)))
              (with-current-buffer buffer
                (should (string-match-p "s1" (buffer-string)))))
            (let ((buffer (lisp-harness-session "s1")))
              (with-current-buffer buffer
                (should (string-match-p "s1" (buffer-string)))))
            (should (member :inspect/kernel
                            (mapcar (lambda (request)
                                      (plist-get request :method))
                                    requests)))
            (let ((session-request
                   (lisp-harness-test-find-request requests :session/get)))
              (should session-request)
              (should (equal '(:id "s1")
                             (plist-get session-request :params)))))
        (dolist (name '("*lisp-harness-kernel*" "*lisp-harness-sessions*"
                        "*lisp-harness-session*"))
          (when (get-buffer name) (kill-buffer name)))))))

(ert-deftest lisp-harness-approval-prompts-and-buffer ()
  (let (requests (pending t))
    (let ((lisp-harness-protocol-transport-function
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
            (let ((buffer (lisp-harness-approvals)))
              (with-current-buffer buffer
                (should (derived-mode-p 'lisp-harness-approval-mode))
                (should buffer-read-only)
                (should (string-match-p "approval-1" (buffer-string)))
                (should (string-match-p ":secure" (buffer-string)))))
            (let ((lisp-harness-read-approval-function (lambda (_approval) t)))
              (let ((decisions (lisp-harness-prompt-pending-approvals)))
                (should (= 1 (length decisions)))
                (should (eq t (plist-get (car decisions) :approved-p)))))
            (let ((decision-request
                   (lisp-harness-test-find-request requests :approval/decide)))
              (should decision-request)
              (should (equal "approval-1"
                             (plist-get (plist-get decision-request :params)
                                        :request-id)))
              (should (eq t (plist-get (plist-get decision-request :params)
                                       :approved))))
            (let ((buffer (get-buffer "*lisp-harness-approvals*")))
              (with-current-buffer buffer
                (should-not (string-match-p "approval-1" (buffer-string))))))
        (when (get-buffer "*lisp-harness-approvals*")
          (kill-buffer "*lisp-harness-approvals*"))))))
