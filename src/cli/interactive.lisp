(in-package #:ailh-cli)

;;; Streaming terminal UI, cooperative cancellation, approvals/questions, and TUI facade

(defclass cli-cancel-state ()
  ((requested-p :initform nil :accessor cli-cancel-state-requested-p)
   (agent-id :initform nil :accessor cli-cancel-state-agent-id)
   (run-id :initform nil :accessor cli-cancel-state-run-id)
   (reason :initform "Interrupted by Ctrl-C." :accessor cli-cancel-state-reason))
  (:documentation "Mutable cancellation state shared by the interactive CLI TUI."))

(defun make-cli-cancel-state ()
  "Create an empty CLI cancel state."
  (make-instance 'cli-cancel-state))

(defun request-cli-cancel (state &key (reason "Interrupted by Ctrl-C."))
  "Request cooperative cancellation of STATE's active CLI run."
  (check-type state cli-cancel-state)
  (setf (cli-cancel-state-reason state) reason
        (cli-cancel-state-requested-p state) t)
  state)

(defclass cli-event-renderer ()
  ((input :initarg :input :reader cli-renderer-input)
   (output :initarg :output :reader cli-renderer-output)
   (error-output :initarg :error-output :reader cli-renderer-error-output)
   (streaming-p :initarg :streaming-p :initform nil :reader cli-renderer-streaming-p)
   (interactive-p :initarg :interactive-p :initform nil :reader cli-renderer-interactive-p)
   (tty-p :initarg :tty-p :initform nil :reader cli-renderer-tty-p)
   (ansi-p :initarg :ansi-p :initform nil :reader cli-renderer-ansi-p)
   (status-p :initarg :status-p :initform nil :reader cli-renderer-status-p)
   (tool-cards-p :initarg :tool-cards-p :initform nil :reader cli-renderer-tool-cards-p)
   (on-event :initarg :on-event :initform nil :reader cli-renderer-on-event)
   (saw-text-p :initform nil :accessor cli-renderer-saw-text-p)
   (streamed-text :initform (make-string-output-stream)
                  :reader %cli-renderer-streamed-stream)
   (last-usage :initform nil :accessor cli-renderer-last-usage)
   (last-event :initform nil :accessor cli-renderer-last-event))
  (:documentation "Base class for streaming CLI event renderers."))

(defun cli-renderer-streamed-text (renderer)
  (get-output-stream-string (%cli-renderer-streamed-stream renderer)))

(defun %cli-debug-status-kind-p (kind)
  (member kind '(:usage :status :step :turn :orchestration :compact
                 :diagnostic :debug :event)
          :test #'eq))

(defun %cli-status-stream-class (kind)
  (if (%cli-debug-status-kind-p kind) :debug :live))

(defun %cli-stream-prefix (stream-class)
  (if (eq stream-class :debug) "[debug]" "[live]"))

(defun %cli-prefix-status-text (stream-class text)
  (format nil "~A ~A" (%cli-stream-prefix stream-class) (or text "")))

(defun %cli-ansi-wrap (renderer code text)
  (if (cli-renderer-ansi-p renderer)
      (format nil "~C[~Am~A~C[0m" #\Escape code text #\Escape)
      text))

(defun %cli-status-ansi-code (stream-class kind)
  (if (eq stream-class :debug)
      "2;90"
      (case kind
        ((:error :cancel :cancelled :tool.denied :tool.failed) "1;31")
        (:warning "1;33")
        ((:approval :question) "1;35")
        ((:tool :tool.requested :tool.started :tool.finished) "1;32")
        ((:assistant :user) "36")
        (t "1;36"))))

(defun %cli-style-status-line (renderer stream-class kind text)
  (%cli-ansi-wrap renderer (%cli-status-ansi-code stream-class kind) text))

(defun %cli-style-assistant-text (renderer text)
  (%cli-ansi-wrap renderer "36" text))

(defgeneric cli-ui-write-text (renderer text)
  (:documentation "Display streamed assistant text TEXT."))
(defgeneric cli-ui-write-line (renderer text &key kind)
  (:documentation "Display one status/tool/approval line of KIND."))
(defgeneric cli-ui-prompt-line (renderer prompt)
  (:documentation "Prompt for one line of input and return it, or :EOF."))
(defgeneric cli-ui-present-final (renderer final-message)
  (:documentation "Present the final assistant message when streaming did not already do so."))
(defgeneric cli-ui-stop (renderer)
  (:documentation "Release UI resources on exit."))
(defgeneric cli-render-event (renderer event)
  (:documentation "Render one control protocol EVENT into RENDERER."))

(defun %ui-write-text (stream text)
  (when (and (stringp text) (plusp (length text)))
    (write-string text stream)
    (finish-output stream)))

(defun %ui-write-line (stream text)
  (let ((value (or text "")))
    (write-string value stream)
    (unless (and (plusp (length value))
                 (char= (char value (1- (length value))) #\Newline))
      (terpri stream))
    (finish-output stream)))

(defmethod cli-ui-write-text ((renderer cli-event-renderer) text)
  (when (and (stringp text) (plusp (length text)))
    (setf (cli-renderer-saw-text-p renderer) t)
    (write-string text (%cli-renderer-streamed-stream renderer))
    (when (cli-renderer-streaming-p renderer)
      (%ui-write-text (cli-renderer-output renderer)
                      (%cli-style-assistant-text renderer text)))))

(defmethod cli-ui-write-line ((renderer cli-event-renderer) text &key kind)
  (when (or (cli-renderer-status-p renderer)
            (member kind '(:approval :question :error :cancel :cancelled
                           :warning :diagnostic :orchestration)
                    :test #'eq))
    (let* ((stream-class (%cli-status-stream-class kind))
           (formatted (%cli-prefix-status-text stream-class text)))
      (%ui-write-line
       (cli-renderer-error-output renderer)
       (%cli-style-status-line renderer stream-class kind formatted)))))

(defmethod cli-ui-prompt-line ((renderer cli-event-renderer) prompt)
  (let ((stream (cli-renderer-error-output renderer))
        (input (cli-renderer-input renderer)))
    (when (and (stringp prompt) (plusp (length prompt)))
      (write-string prompt stream)
      (finish-output stream))
    (read-line input nil :eof)))

(defmethod cli-ui-present-final ((renderer cli-event-renderer) final-message)
  (let ((message (or final-message "")))
    (if (and (cli-renderer-streaming-p renderer)
             (cli-renderer-saw-text-p renderer))
        (let ((streamed (cli-renderer-streamed-text renderer)))
          (when (and (plusp (length streamed))
                     (not (char= (char streamed (1- (length streamed))) #\Newline)))
            (%ui-write-text (cli-renderer-output renderer) (string #\Newline))))
        (%ui-write-line (cli-renderer-output renderer)
                        (%cli-style-assistant-text renderer message)))))

(defmethod cli-ui-stop ((renderer cli-event-renderer))
  (declare (ignore renderer))
  nil)

(defun make-cli-event-renderer (&key input output error-output
                                     streaming-p interactive-p tty-p
                                     (ansi-p nil ansi-p-supplied-p)
                                     (status-p nil status-p-supplied-p)
                                     tool-cards-p on-event)
  "Create a streaming CLI event renderer."
  (make-instance 'cli-event-renderer
                 :input input
                 :output output
                 :error-output error-output
                 :streaming-p (not (null streaming-p))
                 :interactive-p (not (null interactive-p))
                 :tty-p (not (null tty-p))
                 :ansi-p (if ansi-p-supplied-p
                             (not (null ansi-p))
                             (not (null tty-p)))
                 :status-p (if status-p-supplied-p
                               (not (null status-p))
                               (or tty-p streaming-p))
                 :tool-cards-p (not (null tool-cards-p))
                 :on-event on-event))

;;; TUI facade

(defclass cli-tui (cli-event-renderer)
  ((lines :initform nil :accessor cli-tui-lines)
   (line-limit :initarg :line-limit :initform 400 :reader cli-tui-line-limit)
   (current-text :initform "" :accessor cli-tui-current-text)
   (prompt :initform "> " :accessor cli-tui-prompt)
   (status :initform "ready" :accessor cli-tui-status)
   (status-fields :initform nil :accessor cli-tui-status-fields)
   (input-history :initform nil :accessor cli-tui-input-history)
   (command-names :initarg :command-names :initform nil :accessor cli-tui-command-names)
   (active-p :initform nil :accessor cli-tui-active-p)
   (visible-lines :initarg :visible-lines :initform 24 :reader cli-tui-visible-lines)
   (workspace-root :initarg :workspace-root :initform nil
                   :reader cli-tui-workspace-root))
  (:documentation "Interactive terminal UI with rendering, status, and input state."))

(defclass cli-tui-line-record ()
  ((text :initarg :text :reader cli-tui-line-record-text)
   (kind :initarg :kind :initform nil :reader cli-tui-line-record-kind)
   (stream-class :initarg :stream-class :initform :live
                 :reader cli-tui-line-record-stream-class))
  (:documentation "One plain-text TUI scrollback line plus its rendering class."))

(defun make-cli-tui (&key input output error-output
                         streaming-p interactive-p tty-p
                         on-event command-names
                         workspace-root
                         (ansi-p tty-p)
                         (visible-lines 24))
  "Create an interactive CLI TUI object."
  (make-instance 'cli-tui
                 :input input
                 :output output
                 :error-output error-output
                 :streaming-p (not (null streaming-p))
                 :interactive-p (not (null interactive-p))
                 :tty-p (not (null tty-p))
                 :status-p t
                 :tool-cards-p t
                 :on-event on-event
                 :command-names (copy-list command-names)
                 :workspace-root workspace-root
                 :ansi-p (not (null ansi-p))
                 :visible-lines visible-lines))

(defun %split-lines (text)
  (let ((lines '())
        (start 0))
    (loop for index from 0 below (length text)
          when (char= (char text index) #\Newline)
            do (push (subseq text start index) lines)
               (setf start (1+ index)))
    (push (subseq text start) lines)
    (nreverse lines)))

(defun %tui-add-line (tui line &key (stream-class :live) kind)
  (let* ((entry (make-instance 'cli-tui-line-record
                               :text (or line "")
                               :kind kind
                               :stream-class stream-class))
         (lines (append (cli-tui-lines tui) (list entry))))
    (when (> (length lines) (cli-tui-line-limit tui))
      (setf lines (last lines (cli-tui-line-limit tui))))
    (setf (cli-tui-lines tui) lines)
    entry))

(defun cli-tui-add-line (tui text)
  "Append TEXT (splitting newlines) to TUI scrollback and return TUI."
  (check-type tui cli-tui)
  (dolist (line (%split-lines (or text "")))
    (%tui-add-line tui line :stream-class :live :kind :user))
  tui)

(defun cli-tui-set-status (tui message &key fields)
  "Update the TUI status message for STATE."
  (check-type tui cli-tui)
  (setf (cli-tui-status tui) (or message "ready"))
  (when fields
    (setf (cli-tui-status-fields tui) (copy-list fields)))
  tui)

(defun cli-tui-set-status-field (tui key value)
  "Update one field of the TUI status for STATE."
  (check-type tui cli-tui)
  (let ((fields (copy-list (cli-tui-status-fields tui))))
    (setf (getf fields key) value)
    (setf (cli-tui-status-fields tui) fields))
  tui)

(defun cli-tui-record-input (tui line)
  "Record a non-empty input LNINE in TUI history."
  (check-type tui cli-tui)
  (when (and (stringp line)
             (plusp (length (string-trim '(#\Space #\Tab #\Return) line))))
    (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
      (setf (cli-tui-input-history tui)
            (append (remove trimmed (cli-tui-input-history tui) :test #'string=)
                    (list trimmed)))))
  tui)

(defun cli-tui-complete-input (tui input &key (commands nil))
  "Return slash-command or @file completions for INPUT in deterministic order."
  (check-type tui cli-tui)
  (let ((effective (or commands (cli-tui-command-names tui)))
        (text (or input "")))
    (cond
      ((and (plusp (length text))
            (char= (char text 0) #\/)
            (not (find #\Space text)))
       (let ((prefix (string-downcase text)))
         (remove-if-not (lambda (name)
                          (uiop:string-prefix-p prefix
                                                (concatenate 'string "/" (string-downcase name))))
                        effective)))
      ((and (plusp (length text))
            (char= (char text 0) #\@)
            (not (find #\Space text))
            (cli-tui-workspace-root tui))
       (service-attachment-complete text :workspace-root (cli-tui-workspace-root tui)))
      (t nil))))

(defun cli-tui-status-string (tui)
  "Return a rendered TUI status string for STATE."
  (let* ((fields (cli-tui-status-fields tui))
         (parts '()))
    (dolist (key '(:session :model :permission-mode :approval-policy :tool :tokens
                   :plan :goal :todos :tasks :jobs :subagents :workflows))
      (when (getf fields key)
        (push (format nil "~A=~A"
                      (string-downcase (symbol-name key))
                      (getf fields key))
              parts)))
    (when parts
      (push (format nil "status=~A" (cli-tui-status tui)) parts))
    (if parts
        (format nil "~{~A~^ | ~}" (nreverse parts))
        (format nil "status=~A" (cli-tui-status tui)))))

(defun cli-tui-snapshot (tui &key (max-lines nil))
  "Return a deterministic plain-text snapshot of TUI scrollback, status bar, and prompt."
  (check-type tui cli-tui)
  (let* ((lines (cli-tui-lines tui))
         (current (cli-tui-current-text tui))
         (shown (if max-lines (last lines (max 1 max-lines)) lines))
         (all (if (plusp (length current))
                  (append shown (list current))
                  shown)))
    (with-output-to-string (stream)
      (dolist (line all)
        (write-line (if (typep line 'cli-tui-line-record)
                        (cli-tui-line-record-text line)
                        line)
                    stream))
      (write-line (format nil "[~A]" (cli-tui-status-string tui)) stream)
      (write-string (cli-tui-prompt tui) stream)
      (finish-output stream))))

(defun %tui-redraw (tui)
  (when (and (cli-tui-active-p tui) (cli-renderer-ansi-p tui))
    (let ((output (cli-renderer-output tui))
          (lines (cli-tui-lines tui))
          (current (cli-tui-current-text tui)))
      (write-string (format nil "~C[2J~C[H" #\Escape #\Escape) output)
      (let ((visible (last lines (cli-tui-visible-lines tui))))
        (dolist (entry visible)
          (let ((text (if (typep entry 'cli-tui-line-record)
                          (cli-tui-line-record-text entry)
                          entry)))
            (write-string
             (if (typep entry 'cli-tui-line-record)
                 (%cli-style-status-line
                  tui
                  (cli-tui-line-record-stream-class entry)
                  (cli-tui-line-record-kind entry)
                  text)
                 text)
             output))
          (terpri output))
        (when (plusp (length current))
          (write-string (%cli-style-assistant-text tui current) output)
          (terpri output)))
      (write-string (format nil "~C[7m ~A ~C[0m~%" #\Escape (cli-tui-status-string tui) #\Escape)
                    output)
      (write-string (cli-tui-prompt tui) output)
      (finish-output output))))

(defun cli-tui-enter (tui)
  "Enter the full-screen TUI facade when backed by a terminal."
  (check-type tui cli-tui)
  (unless (cli-tui-active-p tui)
    (setf (cli-tui-active-p tui) t)
    (when (cli-renderer-ansi-p tui)
      (%ui-write-text (cli-renderer-output tui)
                      (format nil "~C[?1049h~C[2J~C[H" #\Escape #\Escape #\Escape)))
    (%tui-redraw tui))
  tui)

(defun cli-tui-leave (tui)
  "Leave the full-screen TUI facade and restore the terminal."
  (check-type tui cli-tui)
  (when (cli-tui-active-p tui)
    (setf (cli-tui-active-p tui) nil)
    (when (cli-renderer-ansi-p tui)
      (%ui-write-text (cli-renderer-output tui)
                      (format nil "~C[?1049l" #\Escape)))
    (finish-output (cli-renderer-output tui)))
  tui)

(defmethod cli-ui-write-text ((tui cli-tui) text)
  (when (and (stringp text) (plusp (length text)))
    (setf (cli-renderer-saw-text-p tui) t)
    (write-string text (%cli-renderer-streamed-stream tui))
    (let ((combined (concatenate 'string (cli-tui-current-text tui) text))
          (start 0))
      (loop for index from 0 below (length combined)
            when (char= (char combined index) #\Newline)
            do (%tui-add-line tui (subseq combined start index)
                              :stream-class :live :kind :assistant)
                 (setf start (1+ index)))
      (setf (cli-tui-current-text tui) (subseq combined start))))
  (%tui-redraw tui))

(defun %render-preview (value limit)
  (let* ((text (if (stringp value) value (format nil "~S" value)))
         (collapsed (with-output-to-string (stream)
                      (loop for character across text
                            do (if (member character '(#\Newline #\Return #\Tab))
                                   (write-char #\Space stream)
                                   (write-char character stream))))))
    (if (> (length collapsed) limit)
        (concatenate 'string (subseq collapsed 0 limit) "...")
        collapsed)))

(defun %tool-card-text (kind data)
  (let ((tool-id (or (getf data :tool-id) "?"))
        (phase (case kind
                 (:tool.requested "requested")
                 (:tool.started "started")
                 (:tool.finished "finished")
                 (:tool.denied "denied")
                 (:tool.failed "failed")
                 (t (string-downcase (symbol-name kind)))))
        (rest (case kind
                (:tool.requested
                 (let ((args (getf data :arguments)))
                   (when args (format nil " args=~A" (%render-preview args 120)))))
                (:tool.finished
                 (let ((preview (getf data :output-preview)))
                   (when (and preview (plusp (length preview)))
                     (format nil " result=~A" (%render-preview preview 160)))))
                ((:tool.denied :tool.failed)
                 (let ((condition (getf data :condition)))
                   (when condition (format nil " condition=~A" condition))))
                (t nil))))
    (format nil "+-- tool ~A [~A]~A~%" tool-id phase (or rest ""))))

(defmethod cli-ui-write-line ((tui cli-tui) text &key kind)
  (let* ((stream-class (%cli-status-stream-class kind))
         (formatted (%cli-prefix-status-text stream-class text)))
    (dolist (line (%split-lines formatted))
      (%tui-add-line tui line :stream-class stream-class :kind kind)))
  (%tui-redraw tui))

(defmethod cli-ui-prompt-line ((tui cli-tui) prompt)
  (setf (cli-tui-prompt tui) (or prompt "> "))
  (%tui-redraw tui)
  (unwind-protect
       (read-line (cli-renderer-input tui) nil :eof)
    (setf (cli-tui-prompt tui) "> ")
    (%tui-redraw tui)))

(defmethod cli-ui-present-final ((tui cli-tui) final-message)
  (if (and (cli-renderer-streaming-p tui)
           (cli-renderer-saw-text-p tui))
      (unless (zerop (length (cli-tui-current-text tui)))
        (%tui-add-line tui (cli-tui-current-text tui)
                       :stream-class :live :kind :assistant)
        (setf (cli-tui-current-text tui) ""))
      (dolist (line (%split-lines (or final-message "")))
        (%tui-add-line tui line :stream-class :live :kind :assistant)))
  (%tui-redraw tui))

(defmethod cli-ui-stop ((tui cli-tui))
  (cli-tui-leave tui))

;;; NDJSON renderer

(defclass cli-json-renderer (cli-event-renderer)
  ()
  (:documentation "Line-delimited JSON renderer emitting versioned control event envelopes."))

(defmethod cli-ui-write-text ((renderer cli-json-renderer) text)
  (when (and (stringp text) (plusp (length text)))
    (setf (cli-renderer-saw-text-p renderer) t)
    (write-string text (%cli-renderer-streamed-stream renderer))))

(defmethod cli-ui-write-line ((renderer cli-json-renderer) text &key kind)
  (declare (ignore renderer text kind))
  nil)

(defmethod cli-ui-present-final ((renderer cli-json-renderer) final-message)
  (declare (ignore renderer final-message))
  nil)

(defmethod cli-ui-prompt-line ((renderer cli-json-renderer) prompt)
  (declare (ignore prompt))
  :eof)

(defmethod cli-render-event ((renderer cli-json-renderer) event)
  (setf (cli-renderer-last-event renderer) event)
  (when (eq (getf event :type) :assistant.usage)
    (setf (cli-renderer-last-usage renderer) (getf (getf event :data) :usage)))
  (%cli-json-write (cli-renderer-output renderer)
                   (cli-json-event-envelope event))
  event)

(defun make-cli-json-renderer (&key input output error-output on-event)
  "Create a JSON event renderer for headless CLI output."
  (make-instance 'cli-json-renderer
                 :input input
                 :output output
                 :error-output error-output
                 :streaming-p nil
                 :interactive-p nil
                 :tty-p nil
                 :status-p nil
                 :tool-cards-p nil
                 :on-event on-event))

;;; Event rendering

(defun %status-line (renderer text &key kind)
  (cli-ui-write-line renderer text :kind kind))

(defun %tui-update-status (renderer type data)
  (when (typep renderer 'cli-tui)
    (case type
      (:run.started
       (cli-tui-set-status-field renderer :status "running"))
      (:run.finished
       (cli-tui-set-status-field renderer :status (or (getf data :status) "finished")))
      (:tool.requested
       (cli-tui-set-status-field renderer :tool (getf data :tool-id)))
      (:tool.finished
       (cli-tui-set-status-field renderer :tool nil))
      (:assistant.usage
       (let ((usage (getf data :usage)))
         (cli-tui-set-status-field renderer :tokens
                                   (getf usage :total-tokens))))
      (t nil))))

(defmethod cli-render-event ((renderer cli-event-renderer) event)
  (let* ((type (getf event :type))
         (data (getf event :data)))
    (setf (cli-renderer-last-event renderer) event)
    (%tui-update-status renderer type data)
    (case type
      (:assistant.delta
       (when (and (cli-renderer-streaming-p renderer)
                  (eq (getf data :kind) :text-delta))
         (cli-ui-write-text renderer (or (getf data :text) ""))))
      (:assistant.usage
       (let ((usage (getf data :usage)))
         (setf (cli-renderer-last-usage renderer) usage)
         (%status-line renderer
                       (format nil "[usage] prompt=~A completion=~A total=~A"
                               (getf usage :prompt-tokens)
                               (getf usage :completion-tokens)
                               (getf usage :total-tokens))
                       :kind :usage)))
      (:assistant.stream-finished
       (%status-line renderer
                     (format nil "[assistant] finish=~A~@[ error=~A~]"
                             (getf data :finish-reason)
                             (getf data :error))
                     :kind :status))
      (:tool.requested
       (%status-line renderer
                     (if (cli-renderer-tool-cards-p renderer)
                         (%tool-card-text type data)
                         (format nil "[tool] ~A requested args=~A"
                                 (getf data :tool-id)
                                 (%render-preview (getf data :arguments) 160)))
                     :kind type))
      (:tool.started
       (%status-line renderer
                     (if (cli-renderer-tool-cards-p renderer)
                         (%tool-card-text type data)
                         (format nil "[tool] ~A started" (getf data :tool-id)))
                     :kind type))
      (:tool.finished
       (%status-line renderer
                     (if (cli-renderer-tool-cards-p renderer)
                         (%tool-card-text type data)
                         (format nil "[tool] ~A finished status=~A outcome=~A~@[ result=~A~]"
                                 (getf data :tool-id)
                                 (getf data :status)
                                 (getf data :outcome)
                                 (let ((preview (getf data :output-preview)))
                                   (when (and preview (plusp (length preview)))
                                     (%render-preview preview 160)))))
                     :kind type))
      ((:tool.denied :tool.failed)
       (%status-line renderer
                     (if (cli-renderer-tool-cards-p renderer)
                         (%tool-card-text type data)
                         (format nil "[tool] ~A ~A ~A"
                                 (getf data :tool-id)
                                 (if (eq type :tool.denied) "denied" "failed")
                                 (or (getf data :condition) "")))
                     :kind type))
      (:step.started
       (%status-line renderer
                     (format nil "[step] turn=~A step=~A kind=~A started~@[ tool=~A~]"
                             (getf data :turn) (getf data :step) (getf data :kind)
                             (let ((call (getf data :tool-call)))
                               (and call (getf call :name))))
                     :kind :step))
      (:step.finished
       (%status-line renderer
                     (format nil "[step] turn=~A step=~A kind=~A finished status=~A"
                             (getf data :turn) (getf data :step)
                             (getf data :kind) (or (getf data :status)
                                                   (getf data :finish-reason)))
                     :kind :step))
      (:turn.started
       (%status-line renderer (format nil "[turn] ~A started" (getf data :turn)) :kind :turn))
      (:turn.finished
       (%status-line renderer
                     (format nil "[turn] ~A finished stop-reason=~A"
                             (getf data :turn) (getf data :stop-reason))
                     :kind :turn))
      (:run.started
       (%status-line renderer (format nil "[run] ~A started" (getf data :run-id)) :kind :run))
      (:run.cancel-requested
       (%status-line renderer
                     (format nil "[run] ~A cancellation requested: ~A"
                             (getf data :run-id) (getf data :reason))
                     :kind :run))
      (:run.finished
       (%status-line renderer
                     (format nil "[run] ~A finished status=~A"
                             (getf data :run-id) (getf data :status))
                     :kind :run))
      (:human-command.started
       (%status-line renderer (format nil "[command] /~A" (getf data :command))
                     :kind :command))
      (:human-command.finished
       (%status-line renderer
                     (format nil "[command] /~A finished" (getf data :command))
                     :kind :command))
      (:human-command.failed
       (%status-line renderer
                     (format nil "[command] /~A failed: ~A"
                             (getf data :command) (getf data :condition))
                     :kind :command))
      (:attachment.ingested
       (%status-line renderer
                     (format nil "[attach] ~A (~A bytes, ~A)"
                             (or (getf data :path) (getf data :name))
                             (or (getf data :bytes) 0)
                             (getf data :source))
                     :kind :attachment))
      (:agent.compacted
       (%status-line renderer
                     (format nil "[compact] compacted=~A strategy=~A tokens=~A->~A~@[ reason=~A~]"
                             (getf data :compacted-p)
                             (getf data :strategy)
                             (getf data :tokens-before)
                             (getf data :tokens-after)
                             (getf data :reason))
                     :kind :compact))
      (:orchestration.updated
       (let* ((state (getf data :state))
              (todos (getf state :todos))
              (tasks (getf state :tasks))
              (jobs (getf state :jobs))
              (workflows (getf state :workflow-runs))
              (subagents (getf state :subagents))
              (plan (getf state :plan-mode))
              (goal (getf state :goal))
              (open-subagents
                (count-if-not (lambda (entry)
                                (member (getf entry :status)
                                        '(:settled :error :cancelled)
                                        :test #'eq))
                              subagents)))
         (when (typep renderer 'cli-tui)
           (cli-tui-set-status-field renderer :todos (length todos))
           (cli-tui-set-status-field renderer :tasks (length tasks))
           (cli-tui-set-status-field renderer :jobs (length jobs))
           (cli-tui-set-status-field renderer :subagents open-subagents)
           (cli-tui-set-status-field renderer :workflows (length workflows))
           (cli-tui-set-status-field renderer :plan
                                     (if (and plan (getf plan :enabled-p)) "on" "off"))
           (cli-tui-set-status-field renderer :goal
                                     (and goal (string-downcase
                                                (symbol-name (getf goal :status))))))
         (%status-line
          renderer
          (format nil "[orchestration] todos=~D tasks=~D jobs=~D workflows=~D subagents=~D plan=~A goal=~A"
                  (length todos) (length tasks) (length jobs)
                  (length workflows) (length subagents)
                  (if (and plan (getf plan :enabled-p)) "on" "off")
                  (if goal (string-downcase (symbol-name (getf goal :status))) "-"))
          :kind :orchestration)))
      (t nil)))
  event)

;;; Approval and question handling

(defun %handle-approval-event (renderer service data)
  (let ((request-id (getf data :request-id))
        (tool-id (getf data :tool-id))
        (permission (getf data :permission))
        (arguments (getf data :arguments))
        (approved nil)
        (reason nil))
    (when request-id
      (if (cli-renderer-interactive-p renderer)
          (progn
            (cli-ui-write-line
             renderer
             (format nil "[approval] tool=~A risk=~A requires-approval=~A~%  arguments: ~A"
                     tool-id
                     (getf permission :risk-level)
                     (getf permission :requires-approval-p)
                     (%render-preview arguments 400))
             :kind :approval)
            (let ((answer (cli-ui-prompt-line renderer "Approve tool call? [y/N]: ")))
              (setf approved
                    (and (stringp answer)
                         (not (null
                               (member (string-downcase
                                        (string-trim '(#\Space #\Tab #\Return) answer))
                                       '("y" "yes" "approve" "allow")
                                       :test #'string=))))
                    reason (if approved
                               "Approved in terminal."
                               "Denied in terminal."))))
          (progn
            (setf approved nil
                  reason "Non-interactive run cannot approve tool calls.")
            (cli-ui-write-line
             renderer
             (format nil "[approval] tool=~A auto-denied: non-interactive mode" tool-id)
             :kind :approval)))
      (handler-case
          (progn
            (application-service-decide-approval service request-id approved
                                                 :reason reason)
            (cli-ui-write-line
             renderer
             (format nil "[approval] ~A tool=~A"
                     (if approved "approved" "denied") tool-id)
             :kind :approval))
        (error () nil)))))

(defun %handle-question-event (renderer service data)
  (let ((request-id (getf data :request-id))
        (prompt (or (getf data :prompt) "Question"))
        (options (getf data :options)))
    (when request-id
      (let ((answer
              (if (cli-renderer-interactive-p renderer)
                  (progn
                    (cli-ui-write-line
                     renderer
                     (format nil "[question] ~A~@[~%  options: ~A~]"
                             prompt
                             (and options (%render-preview options 400)))
                     :kind :question)
                    (let ((line (cli-ui-prompt-line renderer "Answer: ")))
                      (if (eq line :eof)
                          ""
                          line)))
                  (progn
                    (cli-ui-write-line
                     renderer
                     (format nil "[question] ~A (auto-answered: non-interactive mode)" prompt)
                     :kind :question)
                    "[non-interactive run: question not answered]"))))
        (handler-case
            (progn
              (application-service-answer-question service request-id answer)
              (cli-ui-write-line renderer "[question] answered" :kind :question))
          (error () nil))))))

(defun %process-cli-event (renderer service run-id event &key agent-id)
  (let* ((type (getf event :type))
         (data (getf event :data))
         (summary nil))
    (cli-render-event renderer event)
    (when (cli-renderer-on-event renderer)
      (funcall (cli-renderer-on-event renderer) event
               (list :service service
                     :agent-id agent-id
                     :run-id run-id)))
    (case type
      (:approval.requested
       (%handle-approval-event renderer service data))
      (:question.requested
       (%handle-question-event renderer service data))
      (:run.finished
       (when (equal (getf data :run-id) run-id)
         (setf summary data))))
    summary))

(defun %find-run-summary (snapshot run-id)
  (find run-id (getf snapshot :runs)
        :key (lambda (run) (getf run :run-id))
        :test #'string=))

(defun run-cli-agent-prompt (host agent-id prompt renderer
                             &key max-turns cancel-state content-blocks)
  "Run AGENT-ID with PROMPT while streaming events into RENDERER.

HOST may be a control host or an application service. Handles approvals and
questions interactively or fails closed non-interactively, and returns the
final run summary plist."
  (let* ((service (ensure-application-service host))
         (start-cursor (application-service-current-cursor service))
         (start-summary (application-service-start-agent-prompt
                         service agent-id prompt
                         :max-turns max-turns
                         :content-blocks content-blocks))
         (run-id (getf start-summary :run-id))
         (cursor start-cursor)
         (final-summary nil))
    (when cancel-state
      (setf (cli-cancel-state-agent-id cancel-state) agent-id
            (cli-cancel-state-run-id cancel-state) run-id))
    (unwind-protect
         (loop
           (when (and cancel-state (cli-cancel-state-requested-p cancel-state))
             (setf (cli-cancel-state-requested-p cancel-state) nil)
             (cli-ui-write-line renderer "[cancel] cancellation requested" :kind :cancel)
             (handler-case
                 (application-service-cancel-agent
                  service agent-id
                  :reason (cli-cancel-state-reason cancel-state))
               (error () nil)))
           (let ((batch nil)
                 (resync nil))
             (handler-case
                 (setf batch (application-service-follow service :after cursor :limit 128))
               (service-control-resync-required () (setf resync t)))
             (if resync
                 (let* ((snapshot (application-service-snapshot service))
                        (summary (%find-run-summary snapshot run-id)))
                   (setf cursor (getf snapshot :cursor))
                   (cli-ui-write-line
                    renderer
                    "[events] event stream resynchronized after bounded-buffer overflow"
                    :kind :status)
                   (when (and summary (not (eq (getf summary :status) :running)))
                     (return summary)))
                 (progn
                   (setf cursor (getf batch :cursor))
                   (dolist (event (getf batch :events))
                     (let ((summary (%process-cli-event renderer service run-id event
                                                         :agent-id agent-id)))
                       (when summary (setf final-summary summary))))
                   (when final-summary (return final-summary))
                   (when (and (null (getf batch :events))
                              (not (getf batch :more-p)))
                     (let* ((snapshot (application-service-snapshot service))
                            (summary (%find-run-summary snapshot run-id)))
                       (when (and summary (not (eq (getf summary :status) :running)))
                         (handler-case
                             (let ((drain (application-service-follow
                                           service :after cursor :limit 128)))
                               (setf cursor (getf drain :cursor))
                               (dolist (event (getf drain :events))
                                 (let ((drained (%process-cli-event
                                                 renderer service run-id event
                                                 :agent-id agent-id)))
                                   (when drained (setf final-summary drained)))))
                           (error () nil))
                         (return (or final-summary summary))))))))
           (application-service-sleep 0.01))
      (when cancel-state
        (setf (cli-cancel-state-requested-p cancel-state) nil)))))

;;; SIGINT cooperative cancellation

(defun %cli-sigint-handler-for (cancel-state)
  (lambda (&rest arguments)
    (declare (ignore arguments))
    (when cancel-state
      (setf (cli-cancel-state-requested-p cancel-state) t))
    nil))

(defun call-with-cli-sigint-handler (function &key enabled cancel-state)
  "Call FUNCTION with a cooperative SIGINT handler for CANCEL-STATE when ENABLED."
  (application-service-call-with-interrupt-handler
   function
   :enabled enabled
   :handler (%cli-sigint-handler-for cancel-state)))
