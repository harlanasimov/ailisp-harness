;;; lisp-harness.el --- Emacs-native inspection for Lisp Harness -*- lexical-binding: t; -*-

;;; Commentary:
;; Read-only Emacs buffers for inspecting Lisp Harness kernels, plugins,
;; sessions, and agent traces through SLY or SLIME control commands.
;;
;; Load this file explicitly or add the repository emacs/ directory to
;; load-path and `(require 'lisp-harness)`; no global Emacs configuration is
;; modified.  In the connected Lisp image, load `lisp-harness/control` and
;; install a control plane (see the repository README).

;;; Code:

(declare-function slime-eval "slime" (form))
(declare-function sly-eval "sly" (form))

(defgroup lisp-harness nil
  "Settings for the Lisp Harness Emacs interface."
  :group 'tools)

(defcustom lisp-harness-eval-function nil
  "Function used to evaluate a Lisp form in the connected image.
It is called with one Lisp form and should return the evaluation result.
When nil, `sly-eval' or `slime-eval' is used when available."
  :type '(choice (const :tag "Use SLY or SLIME" nil) function)
  :group 'lisp-harness)

(defun lisp-harness--eval (form)
  "Evaluate Lisp FORM in the connected Lisp image and return the result."
  (cond
   (lisp-harness-eval-function
    (funcall lisp-harness-eval-function form))
   ((fboundp 'sly-eval)
    (sly-eval form))
   ((fboundp 'slime-eval)
    (slime-eval form))
   (t
    (user-error "Lisp Harness: no SLY or SLIME connection available"))))

(defvar-local lisp-harness--refresh-function nil
  "Buffer-local function that refreshes the current Lisp Harness buffer.")

(defun lisp-harness--revert (&optional _ignore-auto _noconfirm)
  "Refresh the current Lisp Harness inspection buffer."
  (interactive)
  (when lisp-harness--refresh-function
    (funcall lisp-harness--refresh-function)))

(defvar lisp-harness-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "g") #'lisp-harness--revert)
    (define-key map (kbd "q") #'quit-window)
    map)
  "Keymap for `lisp-harness-mode'.")

(define-derived-mode lisp-harness-mode special-mode "Lisp-Harness"
  "Major mode for read-only Lisp Harness inspection buffers.
\\{lisp-harness-mode-map}"
  (setq-local revert-buffer-function #'lisp-harness--revert)
  (setq buffer-read-only t))

(defun lisp-harness--display (buffer-name form)
  "Evaluate Lisp FORM and display its result in BUFFER-NAME."
  (let ((buffer (get-buffer-create buffer-name)))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (format "%s" (lisp-harness--eval form)))
        (unless (derived-mode-p 'lisp-harness-mode)
          (lisp-harness-mode))
        (setq buffer-read-only t)
        (setq lisp-harness--refresh-function
              (lambda ()
                (lisp-harness--display buffer-name form)))
        (goto-char (point-min))))
    (display-buffer buffer)
    buffer))

;;;###autoload
(defun lisp-harness-kernel ()
  "Display the Lisp Harness kernel and plugin summary in a buffer."
  (interactive)
  (lisp-harness--display "*lisp-harness-kernel*"
                         '(lisp-harness.control:render-kernel)))

;;;###autoload
(defun lisp-harness-plugins ()
  "Display registered Lisp Harness plugins in a buffer."
  (interactive)
  (lisp-harness--display "*lisp-harness-plugins*"
                         '(lisp-harness.control:render-plugins)))

;;;###autoload
(defun lisp-harness-sessions ()
  "Display stored Lisp Harness sessions in a buffer."
  (interactive)
  (lisp-harness--display "*lisp-harness-sessions*"
                         '(lisp-harness.control:render-sessions)))

;;;###autoload
(defun lisp-harness-session (session-id)
  "Display Lisp Harness session SESSION-ID in a buffer.
An empty SESSION-ID selects the first session in the selected store."
  (interactive "sSession id (empty for first): ")
  (let ((id (if (string= session-id "") nil session-id)))
    (lisp-harness--display "*lisp-harness-session*"
                           (list 'lisp-harness.control:render-session id))))

;;;###autoload
(defun lisp-harness-agents ()
  "Display registered Lisp Harness agents in a buffer."
  (interactive)
  (lisp-harness--display "*lisp-harness-agents*"
                         '(lisp-harness.control:render-agents)))

;;;###autoload
(defun lisp-harness-agent-trace (agent-id)
  "Display the conversation and trace for Lisp Harness AGENT-ID.
An empty AGENT-ID selects the first registered agent."
  (interactive "sAgent id (empty for first): ")
  (let ((id (if (string= agent-id "") nil agent-id)))
    (lisp-harness--display "*lisp-harness-agent-trace*"
                           (list 'lisp-harness.control:render-agent-trace id))))

(provide 'lisp-harness)

;;; lisp-harness.el ends here
