(in-package #:lisp-harness.cli)

;;; Session and export command handlers

(defun %cli-parse-export-format (value)
  (let ((normalized (string-downcase (or value "json"))))
    (cond
      ((member normalized '("json") :test #'string=) :json)
      ((member normalized '("markdown" "md") :test #'string=) :markdown)
      (t (%usage-error (format nil "Unsupported export format ~S; expected json or markdown." value))))))

(defun %cli-export-text (result format)
  (if (eq format :json)
      (concatenate 'string (cli-json-encode (getf result :data)) (string #\Newline))
      (let ((markdown (or (getf result :markdown) "")))
        (if (and (plusp (length markdown))
                 (char= (char markdown (1- (length markdown))) #\Newline))
            markdown
            (concatenate 'string markdown (string #\Newline))))))

(defun %cli-write-file-text (path text)
  (let* ((target (merge-pathnames path))
         (parent (uiop:pathname-directory-pathname target)))
    (when parent
      (ensure-directories-exist parent))
    (with-open-file (stream target
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (write-string text stream))
    (namestring (truename target))))

(defun %handle-sessions (context service options positional)
  (let* ((output (cli-context-output context))
         (args (cdr positional))
         (subcommand (first args)))
    (unless subcommand
      (%usage-error "sessions requires a subcommand: list, create, resume, update, fork, export, replay, pick, query, projection, search, delete."))
    (cond
      ((string= subcommand "list")
       (let ((data (application-service-session-summaries
                    service
                    :metadata (getf options :metadata)
                    :limit (getf options :limit))))
         (dolist (summary data) (%print-data output summary))))
      ((string= subcommand "create")
       (let ((id (second args)))
         (%print-data output
                      (application-service-session-create
                       service
                       :id id
                       :metadata (getf options :metadata)
                       :title (getf options :title)))))
      ((string= subcommand "resume")
       (let ((id (second args)))
         (unless id (%usage-error "sessions resume requires an id."))
         (%print-data output (application-service-session-resume service id))))
      ((string= subcommand "update")
       (let ((id (second args)))
         (unless id (%usage-error "sessions update requires an id."))
         (unless (or (%cli-option-present-p options :title)
                     (getf options :metadata))
           (%usage-error "sessions update requires --title or --metadata."))
         (%print-data
          output
          (apply #'application-service-session-update service id
                 (append
                  (when (getf options :metadata)
                    (list :metadata (getf options :metadata)))
                  (when (%cli-option-present-p options :title)
                    (list :title (getf options :title))))))))
      ((string= subcommand "fork")
       (let ((source-id (second args))
             (new-id (third args)))
         (unless (and source-id new-id)
           (%usage-error "sessions fork requires SOURCE-ID and NEW-ID."))
         (%print-data
          output
          (apply #'application-service-session-fork service source-id new-id
                 (append
                  (when (%cli-option-present-p options :cut-sequence)
                    (list :cut-sequence (getf options :cut-sequence)))
                  (when (getf options :metadata)
                    (list :metadata (getf options :metadata)))
                  (when (%cli-option-present-p options :title)
                    (list :title (getf options :title))))))))
      ((string= subcommand "export")
       (let ((id (second args)))
         (unless id (%usage-error "sessions export requires an id."))
         (let* ((format (%cli-parse-export-format (getf options :format)))
                (result (apply #'application-service-session-export service id
                               (append
                                (list :format format)
                                (when (%cli-option-present-p options :cut-sequence)
                                  (list :cut-sequence (getf options :cut-sequence))))))
                (text (%cli-export-text result format)))
           (if (getf options :output)
               (let ((written (%cli-write-file-text (getf options :output) text)))
                 (%print-data output
                              (list :id id
                                    :format format
                                    :output written
                                    :bytes (length text))))
               (progn
                 (write-string text output)
                 (finish-output output))))))
      ((string= subcommand "replay")
       (let ((id (second args)))
         (unless id (%usage-error "sessions replay requires an id."))
         (%print-data output (application-service-session-replay service id))))
      ((string= subcommand "pick")
       (%print-data output (%cli-pick-session context service)))
      ((string= subcommand "query")
       (let ((data (application-service-session-query
                    service
                    :id (or (second args) (getf options :id))
                    :metadata (getf options :metadata)
                    :limit (getf options :limit))))
         (dolist (summary data) (%print-data output summary))))
      ((string= subcommand "projection")
       (let ((id (second args)))
         (unless id (%usage-error "sessions projection requires an id."))
         (%print-data
          output
          (application-service-session-projection
           service id
           :include-messages (not (null (getf options :with-messages)))
           :include-trace (not (null (getf options :with-trace)))))))
      ((string= subcommand "search")
       (let ((id (second args))
             (text (third args)))
         (unless (and id text)
           (%usage-error "sessions search requires an id and search text."))
         (let ((matches (application-service-session-search
                         service id text
                         :case-sensitive (not (null (getf options :case-sensitive)))
                         :limit (getf options :limit))))
           (dolist (match matches) (%print-data output match)))))
      ((string= subcommand "delete")
       (let ((id (second args)))
         (unless id (%usage-error "sessions delete requires an id."))
         (%print-data output (application-service-session-delete service id))))
      (t (%usage-error (format nil "Unknown sessions subcommand ~A." subcommand))))))

(defun %handle-export (context service options positional)
  (unless (and (second positional)
               (string= (second positional) "otlp"))
    (%usage-error "export requires the `otlp` subcommand."))
  (let ((session-id (third positional))
        (endpoint (getf options :endpoint))
        (headers (getf options :headers))
        (signal (or (getf options :signal) :logs)))
    (unless session-id
      (%usage-error "export otlp requires a session id."))
    (unless endpoint
      (%usage-error "export otlp requires --endpoint URL."))
    (%print-data
     (cli-context-output context)
     (application-service-export-otlp
      service session-id
      :endpoint endpoint
      :headers headers
      :signal signal
      :max-records (or (getf options :max-records) 100)))))

(defun %cli-pick-session (context service)
  "Prompt for a session by number or id from SERVICE's durable summaries."
  (let ((summaries (application-service-session-summaries service :limit 50))
        (output (cli-context-output context))
        (input (cli-context-input context)))
    (when (null summaries)
      (error 'cli-error
             :reason "No sessions are available to pick."
             :exit-code +exit-not-found+))
    (loop for summary in summaries
          for index from 1
          do (format output "~D) ~A~@[ — ~A~] (events=~D)~%"
                     index
                     (getf summary :id)
                     (getf summary :title)
                     (or (getf summary :event-count) 0)))
    (write-string "Select session [number or id]: " output)
    (finish-output output)
    (let ((line (read-line input nil :eof)))
      (when (eq line :eof)
        (%usage-error "Session picker requires a selection."))
      (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
        (cond
          ((zerop (length trimmed))
           (%usage-error "Session picker selection is empty."))
          ((every #'digit-char-p trimmed)
           (let ((index (parse-integer trimmed)))
             (unless (<= 1 index (length summaries))
               (%usage-error (format nil "Session selection ~D is out of range." index)))
             (nth (1- index) summaries)))
          (t
           (or (find trimmed summaries :key (lambda (summary) (getf summary :id))
                     :test #'string=)
               (let ((found (application-service-session-summaries
                             service :id trimmed :limit 1)))
                 (or (first found)
                     (error 'unknown-session :session-id trimmed))))))))))
