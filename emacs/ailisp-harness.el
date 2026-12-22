;;; ailisp-harness.el --- Emacs-native interface for AILisp Harness -*- lexical-binding: t; -*-

;;; Commentary:
;; Read-only Emacs buffers for inspecting AILisp Harness kernels, plugins,
;; sessions, and agent traces, plus a protocol-backed snapshot/event/approval
;; adapter.  When `ailisp-harness-protocol-transport-function' is set, commands
;; consume the versioned control protocol; otherwise the legacy SLY/SLIME
;; inspection forms are preserved as a compatibility adapter.
;;
;; Load this file explicitly or add the repository emacs/ directory to
;; load-path and `(require 'ailisp-harness)'; no global Emacs configuration is
;; modified.

;;; Code:

(declare-function slime-eval "slime" (form))
(declare-function sly-eval "sly" (form))

(defgroup ailisp-harness nil
  "Settings for the AILisp Harness Emacs interface."
  :group 'tools)

(defcustom ailisp-harness-eval-function nil
  "Function used to evaluate a Lisp form in the connected image.
It is called with one Lisp form and should return the evaluation result.
When nil, `sly-eval' or `slime-eval' is used when available."
  :type '(choice (const :tag "Use SLY or SLIME" nil) function)
  :group 'ailisp-harness)

(defcustom ailisp-harness-protocol-transport-function nil
  "Function sending a control protocol request plist and returning a response.
When nil, the SLY/SLIME bridge calls
`ailh-control:control-default-call'.  When set (for tests or custom
transports), it is called with a request plist containing :version, :id,
:method, and :params, and must return a response plist with :ok and either
:result or :error."
  :type '(choice (const :tag "Use SLY/SLIME bridge" nil) function)
  :group 'ailisp-harness)

(defcustom ailisp-harness-read-approval-function nil
  "Function asking the user to approve an approval plist.
It returns non-nil to approve and nil to deny.  When nil, `y-or-n-p' is used."
  :type '(choice (const :tag "Use y-or-n-p" nil) function)
  :group 'ailisp-harness)

(defconst ailisp-harness-protocol-version 1
  "Control protocol version understood by this Emacs adapter.")

(defvar ailisp-harness--request-counter 0
  "Monotonic request id counter for protocol calls.")

(defun ailisp-harness--eval (form)
  "Evaluate Lisp FORM in the connected Lisp image and return the result."
  (cond
   (ailisp-harness-eval-function
    (funcall ailisp-harness-eval-function form))
   ((fboundp 'sly-eval)
    (sly-eval form))
   ((fboundp 'slime-eval)
    (slime-eval form))
   (t
    (user-error "AILisp Harness: no SLY or SLIME connection available"))))

(defun ailisp-harness--check-response (response)
  "Validate protocol RESPONSE and return its :result or signal a user error."
  (unless (listp response)
    (user-error "AILisp Harness: protocol response must be a plist"))
  (unless (plist-get response :ok)
    (let ((error (plist-get response :error)))
      (user-error "AILisp Harness protocol error (%s): %s"
                  (or (plist-get error :code) "failed")
                  (or (plist-get error :message) "control request failed"))))
  (plist-get response :result))

(defun ailisp-harness--protocol-request (method &optional params)
  "Send METHOD with PARAMS through the versioned control protocol."
  (setq ailisp-harness--request-counter (1+ ailisp-harness--request-counter))
  (let* ((request (list :tag :ailisp-harness-control
                        :version ailisp-harness-protocol-version
                        :id (format "emacs-%d" ailisp-harness--request-counter)
                        :token nil
                        :method method
                        :params params))
         (response
          (if ailisp-harness-protocol-transport-function
              (funcall ailisp-harness-protocol-transport-function request)
            (ailisp-harness--eval
             (list 'ailh-control:control-default-call
                   (list 'quote method)
                   (list 'quote params))))))
    (ailisp-harness--check-response response)))

(defun ailisp-harness--format-data (data)
  "Format protocol DATA as deterministic text for a buffer."
  (if (stringp data)
      data
    (format "%S" data)))

(defvar-local ailisp-harness--refresh-function nil
  "Buffer-local function that refreshes the current AILisp Harness buffer.")

(defun ailisp-harness--revert (&optional _ignore-auto _noconfirm)
  "Refresh the current AILisp Harness inspection buffer."
  (interactive)
  (when ailisp-harness--refresh-function
    (funcall ailisp-harness--refresh-function)))

(defvar ailisp-harness-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "g") #'ailisp-harness--revert)
    (define-key map (kbd "q") #'quit-window)
    map)
  "Keymap for `ailisp-harness-mode'.")

(define-derived-mode ailisp-harness-mode special-mode "AILisp Harness"
  "Major mode for read-only AILisp Harness inspection buffers.
\\{ailisp-harness-mode-map}"
  (setq-local revert-buffer-function #'ailisp-harness--revert)
  (setq buffer-read-only t))

(defun ailisp-harness--display (buffer-name form)
  "Evaluate Lisp FORM and display its result in BUFFER-NAME."
  (let ((buffer (get-buffer-create buffer-name)))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (format "%s" (ailisp-harness--eval form)))
        (unless (derived-mode-p 'ailisp-harness-mode)
          (ailisp-harness-mode))
        (setq buffer-read-only t)
        (setq ailisp-harness--refresh-function
              (lambda ()
                (ailisp-harness--display buffer-name form)))
        (goto-char (point-min))))
    (display-buffer buffer)
    buffer))

(defun ailisp-harness--display-protocol (buffer-name method &optional params)
  "Request METHOD through the control protocol and display it in BUFFER-NAME."
  (let ((buffer (get-buffer-create buffer-name)))
    (with-current-buffer buffer
      (let ((inhibit-read-only t)
            (data (ailisp-harness--protocol-request method params)))
        (erase-buffer)
        (insert (ailisp-harness--format-data data))
        (unless (derived-mode-p 'ailisp-harness-mode)
          (ailisp-harness-mode))
        (setq buffer-read-only t)
        (setq ailisp-harness--refresh-function
              (lambda ()
                (ailisp-harness--display-protocol buffer-name method params)))
        (goto-char (point-min))))
    (display-buffer buffer)
    buffer))

(defun ailisp-harness--inspect (buffer-name method params form)
  "Display either a protocol inspection or legacy FORM in BUFFER-NAME."
  (if ailisp-harness-protocol-transport-function
      (ailisp-harness--display-protocol buffer-name method params)
    (ailisp-harness--display buffer-name form)))

;;;###autoload
(defun ailisp-harness-kernel ()
  "Display the AILisp Harness kernel and plugin summary in a buffer."
  (interactive)
  (ailisp-harness--inspect "*ailisp-harness-kernel*"
                         :inspect/kernel nil
                         '(ailh-control:render-kernel)))

;;;###autoload
(defun ailisp-harness-plugins ()
  "Display registered AILisp Harness plugins in a buffer."
  (interactive)
  (ailisp-harness--inspect "*ailisp-harness-plugins*"
                         :inspect/plugins nil
                         '(ailh-control:render-plugins)))

;;;###autoload
(defun ailisp-harness-sessions ()
  "Display stored AILisp Harness sessions in a buffer."
  (interactive)
  (ailisp-harness--inspect "*ailisp-harness-sessions*"
                         :session/list nil
                         '(ailh-control:render-sessions)))

;;;###autoload
(defun ailisp-harness-session (session-id)
  "Display AILisp Harness session SESSION-ID in a buffer.
An empty SESSION-ID selects the first session in the selected store."
  (interactive "sSession id (empty for first): ")
  (let ((id (if (string= session-id "") nil session-id)))
    (if (and ailisp-harness-protocol-transport-function (null id))
        (let ((sessions (ailisp-harness--protocol-request :session/list nil)))
          (unless sessions
            (user-error "AILisp Harness: no sessions available"))
          (ailisp-harness--display-protocol
           "*ailisp-harness-session*" :session/get
           (list :id (plist-get (car sessions) :id))))
      (ailisp-harness--inspect "*ailisp-harness-session*"
                             :session/get (list :id id)
                             (list 'ailh-control:render-session id)))))

;;;###autoload
(defun ailisp-harness-agents ()
  "Display registered AILisp Harness agents in a buffer."
  (interactive)
  (ailisp-harness--inspect "*ailisp-harness-agents*"
                         :inspect/agents nil
                         '(ailh-control:render-agents)))

;;;###autoload
(defun ailisp-harness-agent-trace (agent-id)
  "Display the conversation and trace for AILisp Harness AGENT-ID.
An empty AGENT-ID selects the first registered agent."
  (interactive "sAgent id (empty for first): ")
  (let ((id (if (string= agent-id "") nil agent-id)))
    (ailisp-harness--inspect "*ailisp-harness-agent-trace*"
                           :inspect/agent-trace (list :agent-id id)
                           (list 'ailh-control:render-agent-trace id))))

;;; Protocol-backed snapshot, events, and approvals

(defvar-local ailisp-harness--snapshot-cursor nil
  "Cursor from the most recent protocol snapshot in this buffer.")

(defun ailisp-harness--render-snapshot (snapshot)
  "Render protocol SNAPSHOT plist as human-readable text."
  (format "AILisp Harness Snapshot (protocol v%s)\nCursor: %s\nKernels: %s\nAgents: %s\nSessions: %s\nApprovals: %s\nQuestions: %s\n\n%S\n"
          (plist-get snapshot :protocol-version)
          (plist-get snapshot :cursor)
          (length (plist-get snapshot :kernels))
          (length (plist-get snapshot :agents))
          (length (plist-get snapshot :sessions))
          (length (plist-get snapshot :approvals))
          (length (plist-get snapshot :questions))
          snapshot))

;;;###autoload
(defun ailisp-harness-snapshot ()
  "Display a protocol snapshot and record its event cursor."
  (interactive)
  (let ((buffer (get-buffer-create "*ailisp-harness-snapshot*")))
    (with-current-buffer buffer
      (let* ((inhibit-read-only t)
             (snapshot (ailisp-harness--protocol-request :snapshot nil)))
        (erase-buffer)
        (insert (ailisp-harness--render-snapshot snapshot))
        (unless (derived-mode-p 'ailisp-harness-mode)
          (ailisp-harness-mode))
        (setq ailisp-harness--snapshot-cursor (plist-get snapshot :cursor))
        (setq buffer-read-only t)
        (setq ailisp-harness--refresh-function #'ailisp-harness-snapshot)
        (goto-char (point-min))))
    (display-buffer buffer)
    buffer))

(defvar-local ailisp-harness--events-cursor 0
  "Next event cursor for the current events buffer.")

(defun ailisp-harness--format-event (event)
  "Format one protocol EVENT as a buffer line."
  (format "#%S %S %S\n"
          (plist-get event :sequence)
          (plist-get event :type)
          (plist-get event :data)))

(defun ailisp-harness--refresh-events ()
  "Follow events from `ailisp-harness--events-cursor' and append them."
  (let* ((result (ailisp-harness--protocol-request
                  :follow
                  (list :after ailisp-harness--events-cursor :limit 100)))
         (events (plist-get result :events))
         (next-cursor (plist-get result :cursor)))
    (let ((inhibit-read-only t))
      (goto-char (point-max))
      (dolist (event events)
        (insert (ailisp-harness--format-event event))))
    (setq ailisp-harness--events-cursor (or next-cursor
                                          ailisp-harness--events-cursor))
    result))

;;;###autoload
(defun ailisp-harness-events (&optional after)
  "Display protocol events from cursor AFTER, then follow on refresh."
  (interactive)
  (let ((buffer (get-buffer-create "*ailisp-harness-events*")))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "AILisp Harness Events\n"))
      (unless (derived-mode-p 'ailisp-harness-mode)
        (ailisp-harness-mode))
      (setq ailisp-harness--events-cursor (or after 0))
      (setq buffer-read-only t)
      (setq ailisp-harness--refresh-function #'ailisp-harness--refresh-events)
      (ailisp-harness--refresh-events)
      (goto-char (point-min)))
    (display-buffer buffer)
    buffer))

;;;###autoload
(defun ailisp-harness-follow-events ()
  "Follow new protocol events into the current events buffer."
  (interactive)
  (unless (derived-mode-p 'ailisp-harness-mode)
    (user-error "Not in an AILisp Harness events buffer"))
  (ailisp-harness--refresh-events))

(defvar-local ailisp-harness--approval-requests nil
  "Latest approval plist list displayed in this buffer.")

(defun ailisp-harness--render-approval (approval)
  "Format one approval APPROVAL plist as a buffer line."
  (format "%s status=%S tool=%S args=%S reason=%S\n"
          (plist-get approval :request-id)
          (plist-get approval :status)
          (plist-get approval :tool-id)
          (plist-get approval :arguments)
          (plist-get approval :reason)))

(defun ailisp-harness--refresh-approvals ()
  "Refresh the current approvals buffer through the control protocol."
  (let* ((approvals (ailisp-harness--protocol-request
                     :approval/list '(:pending-only t)))
         (inhibit-read-only t))
    (erase-buffer)
    (insert "AILisp Harness Approvals\n")
    (dolist (approval approvals)
      (insert (ailisp-harness--render-approval approval)))
    (setq ailisp-harness--approval-requests approvals)
    (goto-char (point-min))
    approvals))

(defun ailisp-harness--first-pending-approval-id ()
  "Return the first pending approval request id in the current buffer."
  (let ((pending (or ailisp-harness--approval-requests
                     (ailisp-harness--protocol-request
                      :approval/list '(:pending-only t)))))
    (or (plist-get (car pending) :request-id)
        (user-error "AILisp Harness: no pending approval request"))))

(defun ailisp-harness-decide-approval (request-id approved &optional reason)
  "Decide approval REQUEST-ID with APPROVED and optional REASON."
  (ailisp-harness--protocol-request
   :approval/decide
   (list :request-id request-id
         :approved (if approved t nil)
         :reason reason)))

(defun ailisp-harness--refresh-approval-buffer-if-present ()
  "Refresh the approvals buffer when it exists."
  (let ((buffer (get-buffer "*ailisp-harness-approvals*")))
    (when buffer
      (with-current-buffer buffer
        (ailisp-harness--refresh-approvals)))))

;;;###autoload
(defun ailisp-harness-approve (&optional request-id)
  "Approve pending approval REQUEST-ID, or the first pending request."
  (interactive)
  (let ((id (or request-id (ailisp-harness--first-pending-approval-id))))
    (prog1 (ailisp-harness-decide-approval id t "Approved from Emacs.")
      (ailisp-harness--refresh-approval-buffer-if-present))))

;;;###autoload
(defun ailisp-harness-deny (&optional request-id)
  "Deny pending approval REQUEST-ID, or the first pending request."
  (interactive)
  (let ((id (or request-id (ailisp-harness--first-pending-approval-id))))
    (prog1 (ailisp-harness-decide-approval id nil "Denied from Emacs.")
      (ailisp-harness--refresh-approval-buffer-if-present))))

(defvar ailisp-harness-approval-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "g") #'ailisp-harness--revert)
    (define-key map (kbd "a") #'ailisp-harness-approve)
    (define-key map (kbd "d") #'ailisp-harness-deny)
    (define-key map (kbd "q") #'quit-window)
    map)
  "Keymap for `ailisp-harness-approval-mode'.")

(define-derived-mode ailisp-harness-approval-mode special-mode "AILisp Harness Approvals"
  "Major mode for AILisp Harness approval request buffers.
\\{ailisp-harness-approval-mode-map}"
  (setq-local revert-buffer-function #'ailisp-harness--revert)
  (setq buffer-read-only t))

;;;###autoload
(defun ailisp-harness-approvals ()
  "Display pending control protocol approval requests."
  (interactive)
  (let ((buffer (get-buffer-create "*ailisp-harness-approvals*")))
    (with-current-buffer buffer
      (unless (derived-mode-p 'ailisp-harness-approval-mode)
        (ailisp-harness-approval-mode))
      (setq ailisp-harness--refresh-function #'ailisp-harness--refresh-approvals)
      (ailisp-harness--refresh-approvals))
    (display-buffer buffer)
    buffer))

;;;###autoload
(defun ailisp-harness-prompt-pending-approvals ()
  "Prompt for each pending approval and send its decision to the host."
  (interactive)
  (let ((approvals (ailisp-harness--protocol-request
                    :approval/list '(:pending-only t)))
        (decisions nil))
    (dolist (approval approvals)
      (when (eq (plist-get approval :status) :pending)
        (let* ((reader (or ailisp-harness-read-approval-function
                           (lambda (item)
                             (y-or-n-p (format "Approve tool %s? "
                                               (plist-get item :tool-id))))))
               (approved (funcall reader approval))
               (request-id (plist-get approval :request-id)))
          (push (ailisp-harness-decide-approval
                 request-id approved
                 (if approved "Approved from Emacs." "Denied from Emacs."))
                decisions))))
    (ailisp-harness--refresh-approval-buffer-if-present)
    (nreverse decisions)))

;;;###autoload
(defun ailisp-harness-prompt (agent-id prompt &optional wait)
  "Send PROMPT to control AGENT-ID, optionally waiting with WAIT."
  (interactive "sAgent id: \nsPrompt: ")
  (ailisp-harness--protocol-request
   :agent/prompt
   (list :agent-id agent-id
         :prompt prompt
         :wait (if wait t nil))))

(provide 'ailisp-harness)

;;; ailisp-harness.el ends here
