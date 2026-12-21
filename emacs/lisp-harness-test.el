;;; lisp-harness-test.el --- ERT tests for Lisp Harness Emacs interface -*- lexical-binding: t; -*-

;;; Commentary:
;; Deterministic tests for the Elisp inspection buffers using an injected
;; evaluation function instead of requiring a live SLY/SLIME connection.

;;; Code:

(require 'ert)
(require 'lisp-harness)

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
