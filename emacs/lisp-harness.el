;;; lisp-harness.el --- Emacs-native interface for Lisp Harness -*- lexical-binding: t; -*-

;;; Commentary:
;; Read-only Emacs buffers for inspecting Lisp Harness kernels, plugins,
;; sessions, and agent traces, plus a protocol-backed snapshot/event/approval
;; adapter.  When `lisp-harness-protocol-transport-function' is set, commands
;; consume the versioned control protocol; otherwise the legacy SLY/SLIME
;; inspection forms are preserved as a compatibility adapter.
;;
;; Load this file explicitly or add the repository emacs/ directory to
;; load-path and `(require 'lisp-harness)'; no global Emacs configuration is
;; modified.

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

(defcustom lisp-harness-protocol-transport-function nil
  "Function sending a control protocol request plist and returning a response.
When nil, the SLY/SLIME bridge calls
`lisp-harness.control:control-default-call'.  When set (for tests or custom
transports), it is called with a request plist containing :version, :id,
:method, and :params, and must return a response plist with :ok and either
:result or :error."
  :type '(choice (const :tag "Use SLY/SLIME bridge" nil) function)
  :group 'lisp-harness)

(defcustom lisp-harness-read-approval-function nil
  "Function asking the user to approve an approval plist.
It returns non-nil to approve and nil to deny.  When nil, `y-or-n-p' is used."
  :type '(choice (const :tag "Use y-or-n-p" nil) function)
  :group 'lisp-harness)

(defconst lisp-harness-protocol-version 1
  "Control protocol version understood by this Emacs adapter.")

(defvar lisp-harness--request-counter 0
  "Monotonic request id counter for protocol calls.")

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

(defun lisp-harness--check-response (response)
  "Validate protocol RESPONSE and return its :result or signal a user error."
  (unless (listp response)
    (user-error "Lisp Harness: protocol response must be a plist"))
  (unless (plist-get response :ok)
    (let ((error (plist-get response :error)))
      (user-error "Lisp Harness protocol error (%s): %s"
                  (or (plist-get error :code) "failed")
                  (or (plist-get error :message) "control request failed"))))
  (plist-get response :result))

(defun lisp-harness--protocol-request (method &optional params)
  "Send METHOD with PARAMS through the versioned control protocol."
  (setq lisp-harness--request-counter (1+ lisp-harness--request-counter))
  (let* ((request (list :tag :lisp-harness-control
                        :version lisp-harness-protocol-version
                        :id (format "emacs-%d" lisp-harness--request-counter)
                        :token nil
                        :method method
                        :params params))
         (response
          (if lisp-harness-protocol-transport-function
              (funcall lisp-harness-protocol-transport-function request)
            (lisp-harness--eval
             (list 'lisp-harness.control:control-default-call
                   (list 'quote method)
                   (list 'quote params))))))
    (lisp-harness--check-response response)))

(defun lisp-harness--format-data (data)
  "Format protocol DATA as deterministic text for a buffer."
  (if (stringp data)
      data
    (format "%S" data)))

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

(defun lisp-harness--display-protocol (buffer-name method &optional params)
  "Request METHOD through the control protocol and display it in BUFFER-NAME."
  (let ((buffer (get-buffer-create buffer-name)))
    (with-current-buffer buffer
      (let ((inhibit-read-only t)
            (data (lisp-harness--protocol-request method params)))
        (erase-buffer)
        (insert (lisp-harness--format-data data))
        (unless (derived-mode-p 'lisp-harness-mode)
          (lisp-harness-mode))
        (setq buffer-read-only t)
        (setq lisp-harness--refresh-function
              (lambda ()
                (lisp-harness--display-protocol buffer-name method params)))
        (goto-char (point-min))))
    (display-buffer buffer)
    buffer))

(defun lisp-harness--inspect (buffer-name method params form)
  "Display either a protocol inspection or legacy FORM in BUFFER-NAME."
  (if lisp-harness-protocol-transport-function
      (lisp-harness--display-protocol buffer-name method params)
    (lisp-harness--display buffer-name form)))

;;;###autoload
(defun lisp-harness-kernel ()
  "Display the Lisp Harness kernel and plugin summary in a buffer."
  (interactive)
  (lisp-harness--inspect "*lisp-harness-kernel*"
                         :inspect/kernel nil
                         '(lisp-harness.control:render-kernel)))

;;;###autoload
(defun lisp-harness-plugins ()
  "Display registered Lisp Harness plugins in a buffer."
  (interactive)
  (lisp-harness--inspect "*lisp-harness-plugins*"
                         :inspect/plugins nil
                         '(lisp-harness.control:render-plugins)))

;;;###autoload
(defun lisp-harness-sessions ()
  "Display stored Lisp Harness sessions in a buffer."
  (interactive)
  (lisp-harness--inspect "*lisp-harness-sessions*"
                         :session/list nil
                         '(lisp-harness.control:render-sessions)))

;;;###autoload
(defun lisp-harness-session (session-id)
  "Display Lisp Harness session SESSION-ID in a buffer.
An empty SESSION-ID selects the first session in the selected store."
  (interactive "sSession id (empty for first): ")
  (let ((id (if (string= session-id "") nil session-id)))
    (if (and lisp-harness-protocol-transport-function (null id))
        (let ((sessions (lisp-harness--protocol-request :session/list nil)))
          (unless sessions
            (user-error "Lisp Harness: no sessions available"))
          (lisp-harness--display-protocol
           "*lisp-harness-session*" :session/get
           (list :id (plist-get (car sessions) :id))))
      (lisp-harness--inspect "*lisp-harness-session*"
                             :session/get (list :id id)
                             (list 'lisp-harness.control:render-session id)))))

;;;###autoload
(defun lisp-harness-agents ()
  "Display registered Lisp Harness agents in a buffer."
  (interactive)
  (lisp-harness--inspect "*lisp-harness-agents*"
                         :inspect/agents nil
                         '(lisp-harness.control:render-agents)))

;;;###autoload
(defun lisp-harness-agent-trace (agent-id)
  "Display the conversation and trace for Lisp Harness AGENT-ID.
An empty AGENT-ID selects the first registered agent."
  (interactive "sAgent id (empty for first): ")
  (let ((id (if (string= agent-id "") nil agent-id)))
    (lisp-harness--inspect "*lisp-harness-agent-trace*"
                           :inspect/agent-trace (list :agent-id id)
                           (list 'lisp-harness.control:render-agent-trace id))))

;;; Protocol-backed snapshot, events, and approvals

(defvar-local lisp-harness--snapshot-cursor nil
  "Cursor from the most recent protocol snapshot in this buffer.")

(defun lisp-harness--render-snapshot (snapshot)
  "Render protocol SNAPSHOT plist as human-readable text."
  (format "Lisp Harness Snapshot (protocol v%s)\nCursor: %s\nKernels: %s\nAgents: %s\nSessions: %s\nApprovals: %s\nQuestions: %s\n\n%S\n"
          (plist-get snapshot :protocol-version)
          (plist-get snapshot :cursor)
          (length (plist-get snapshot :kernels))
          (length (plist-get snapshot :agents))
          (length (plist-get snapshot :sessions))
          (length (plist-get snapshot :approvals))
          (length (plist-get snapshot :questions))
          snapshot))

;;;###autoload
(defun lisp-harness-snapshot ()
  "Display a protocol snapshot and record its event cursor."
  (interactive)
  (let ((buffer (get-buffer-create "*lisp-harness-snapshot*")))
    (with-current-buffer buffer
      (let* ((inhibit-read-only t)
             (snapshot (lisp-harness--protocol-request :snapshot nil)))
        (erase-buffer)
        (insert (lisp-harness--render-snapshot snapshot))
        (unless (derived-mode-p 'lisp-harness-mode)
          (lisp-harness-mode))
        (setq lisp-harness--snapshot-cursor (plist-get snapshot :cursor))
        (setq buffer-read-only t)
        (setq lisp-harness--refresh-function #'lisp-harness-snapshot)
        (goto-char (point-min))))
    (display-buffer buffer)
    buffer))

(defvar-local lisp-harness--events-cursor 0
  "Next event cursor for the current events buffer.")

(defun lisp-harness--format-event (event)
  "Format one protocol EVENT as a buffer line."
  (format "#%S %S %S\n"
          (plist-get event :sequence)
          (plist-get event :type)
          (plist-get event :data)))

(defun lisp-harness--refresh-events ()
  "Follow events from `lisp-harness--events-cursor' and append them."
  (let* ((result (lisp-harness--protocol-request
                  :follow
                  (list :after lisp-harness--events-cursor :limit 100)))
         (events (plist-get result :events))
         (next-cursor (plist-get result :cursor)))
    (let ((inhibit-read-only t))
      (goto-char (point-max))
      (dolist (event events)
        (insert (lisp-harness--format-event event))))
    (setq lisp-harness--events-cursor (or next-cursor
                                          lisp-harness--events-cursor))
    result))

;;;###autoload
(defun lisp-harness-events (&optional after)
  "Display protocol events from cursor AFTER, then follow on refresh."
  (interactive)
  (let ((buffer (get-buffer-create "*lisp-harness-events*")))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "Lisp Harness Events\n"))
      (unless (derived-mode-p 'lisp-harness-mode)
        (lisp-harness-mode))
      (setq lisp-harness--events-cursor (or after 0))
      (setq buffer-read-only t)
      (setq lisp-harness--refresh-function #'lisp-harness--refresh-events)
      (lisp-harness--refresh-events)
      (goto-char (point-min)))
    (display-buffer buffer)
    buffer))

;;;###autoload
(defun lisp-harness-follow-events ()
  "Follow new protocol events into the current events buffer."
  (interactive)
  (unless (derived-mode-p 'lisp-harness-mode)
    (user-error "Not in a Lisp Harness events buffer"))
  (lisp-harness--refresh-events))

(defvar-local lisp-harness--approval-requests nil
  "Latest approval plist list displayed in this buffer.")

(defun lisp-harness--render-approval (approval)
  "Format one approval APPROVAL plist as a buffer line."
  (format "%s status=%S tool=%S args=%S reason=%S\n"
          (plist-get approval :request-id)
          (plist-get approval :status)
          (plist-get approval :tool-id)
          (plist-get approval :arguments)
          (plist-get approval :reason)))

(defun lisp-harness--refresh-approvals ()
  "Refresh the current approvals buffer through the control protocol."
  (let* ((approvals (lisp-harness--protocol-request
                     :approval/list '(:pending-only t)))
         (inhibit-read-only t))
    (erase-buffer)
    (insert "Lisp Harness Approvals\n")
    (dolist (approval approvals)
      (insert (lisp-harness--render-approval approval)))
    (setq lisp-harness--approval-requests approvals)
    (goto-char (point-min))
    approvals))

(defun lisp-harness--first-pending-approval-id ()
  "Return the first pending approval request id in the current buffer."
  (let ((pending (or lisp-harness--approval-requests
                     (lisp-harness--protocol-request
                      :approval/list '(:pending-only t)))))
    (or (plist-get (car pending) :request-id)
        (user-error "Lisp Harness: no pending approval request"))))

(defun lisp-harness-decide-approval (request-id approved &optional reason)
  "Decide approval REQUEST-ID with APPROVED and optional REASON."
  (lisp-harness--protocol-request
   :approval/decide
   (list :request-id request-id
         :approved (if approved t nil)
         :reason reason)))

(defun lisp-harness--refresh-approval-buffer-if-present ()
  "Refresh the approvals buffer when it exists."
  (let ((buffer (get-buffer "*lisp-harness-approvals*")))
    (when buffer
      (with-current-buffer buffer
        (lisp-harness--refresh-approvals)))))

;;;###autoload
(defun lisp-harness-approve (&optional request-id)
  "Approve pending approval REQUEST-ID, or the first pending request."
  (interactive)
  (let ((id (or request-id (lisp-harness--first-pending-approval-id))))
    (prog1 (lisp-harness-decide-approval id t "Approved from Emacs.")
      (lisp-harness--refresh-approval-buffer-if-present))))

;;;###autoload
(defun lisp-harness-deny (&optional request-id)
  "Deny pending approval REQUEST-ID, or the first pending request."
  (interactive)
  (let ((id (or request-id (lisp-harness--first-pending-approval-id))))
    (prog1 (lisp-harness-decide-approval id nil "Denied from Emacs.")
      (lisp-harness--refresh-approval-buffer-if-present))))

(defvar lisp-harness-approval-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "g") #'lisp-harness--revert)
    (define-key map (kbd "a") #'lisp-harness-approve)
    (define-key map (kbd "d") #'lisp-harness-deny)
    (define-key map (kbd "q") #'quit-window)
    map)
  "Keymap for `lisp-harness-approval-mode'.")

(define-derived-mode lisp-harness-approval-mode special-mode "Lisp-Harness-Approvals"
  "Major mode for Lisp Harness approval request buffers.
\\{lisp-harness-approval-mode-map}"
  (setq-local revert-buffer-function #'lisp-harness--revert)
  (setq buffer-read-only t))

;;;###autoload
(defun lisp-harness-approvals ()
  "Display pending control protocol approval requests."
  (interactive)
  (let ((buffer (get-buffer-create "*lisp-harness-approvals*")))
    (with-current-buffer buffer
      (unless (derived-mode-p 'lisp-harness-approval-mode)
        (lisp-harness-approval-mode))
      (setq lisp-harness--refresh-function #'lisp-harness--refresh-approvals)
      (lisp-harness--refresh-approvals))
    (display-buffer buffer)
    buffer))

;;;###autoload
(defun lisp-harness-prompt-pending-approvals ()
  "Prompt for each pending approval and send its decision to the host."
  (interactive)
  (let ((approvals (lisp-harness--protocol-request
                    :approval/list '(:pending-only t)))
        (decisions nil))
    (dolist (approval approvals)
      (when (eq (plist-get approval :status) :pending)
        (let* ((reader (or lisp-harness-read-approval-function
                           (lambda (item)
                             (y-or-n-p (format "Approve tool %s? "
                                               (plist-get item :tool-id))))))
               (approved (funcall reader approval))
               (request-id (plist-get approval :request-id)))
          (push (lisp-harness-decide-approval
                 request-id approved
                 (if approved "Approved from Emacs." "Denied from Emacs."))
                decisions))))
    (lisp-harness--refresh-approval-buffer-if-present)
    (nreverse decisions)))

;;;###autoload
(defun lisp-harness-prompt (agent-id prompt &optional wait)
  "Send PROMPT to control AGENT-ID, optionally waiting with WAIT."
  (interactive "sAgent id: \nsPrompt: ")
  (lisp-harness--protocol-request
   :agent/prompt
   (list :agent-id agent-id
         :prompt prompt
         :wait (if wait t nil))))

(provide 'lisp-harness)

;;; lisp-harness.el ends here
