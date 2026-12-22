(in-package #:lisp-harness.integrations)

;;; LSP document synchronization and guarded editing helpers

(defun %lsp-require-capability (client key label)
  (let ((capabilities (lsp-client-capabilities client)))
    (unless (and (listp capabilities) (getf capabilities key))
      (error 'lsp-capability-error
             :server-id (%lsp-server-id client)
             :reason (format nil "LSP server does not advertise ~A." label)))))

(defun %lsp-check-text-bytes (text context)
  (unless (stringp text)
    (%data-error "~A must be a string." context))
  (when (> (%utf8-length text) +integration-max-result-bytes+)
    (error 'lsp-payload-too-large
           :reason (format nil "~A exceeds the ~D byte integration limit."
                           context +integration-max-result-bytes+)))
  text)

(defun %lsp-read-source-text (path)
  (let* ((canonical (%canonical-existing-file path "LSP document"))
         (text (handler-case
                   (with-open-file (stream canonical :direction :input :external-format :utf-8)
                     (with-output-to-string (output)
                       (loop for character = (read-char stream nil nil)
                             while character
                             do (write-char character output))))
                 (error (condition)
                   (error 'lsp-edit-error
                          :reason (format nil "Could not read LSP document ~A: ~A"
                                          path condition))))))
    (%lsp-check-text-bytes text "LSP document text")))

(defun %lsp-notify-unlocked (client method params &key cancellation-token timeout)
  (let ((deadline (%lsp-current-deadline client timeout)))
    (%lsp-write-message
     client
     (make-json-object (list (cons "jsonrpc" "2.0")
                             (cons "method" method)
                             (cons "params" params)))
     :deadline deadline
     :cancellation-token cancellation-token)))

(defun %lsp-document-summary (entry)
  (list :uri (getf entry :uri)
        :path (namestring (getf entry :path))
        :version (getf entry :version)
        :language-id (getf entry :language-id)))

(defun %lsp-send-did-open-unlocked (client canonical uri language-id text version
                                           cancellation-token timeout)
  (let ((params
          (make-json-object
           (list (cons "textDocument"
                       (make-json-object
                        (list (cons "uri" uri)
                              (cons "languageId" language-id)
                              (cons "version" version)
                              (cons "text" text))))))))
    (%lsp-notify-unlocked client "textDocument/didOpen" params
                          :cancellation-token cancellation-token
                          :timeout timeout)
    (let ((entry (list :uri uri :path canonical :language-id language-id
                       :version version :text text)))
      (setf (gethash uri (%lsp-client-open-documents client)) entry)
      entry)))

(defun %lsp-send-did-change-unlocked (client entry text version
                                             cancellation-token timeout)
  (let ((params
          (make-json-object
           (list (cons "textDocument"
                       (make-json-object
                        (list (cons "uri" (getf entry :uri))
                              (cons "version" version))))
                 (cons "contentChanges"
                       (make-json-array
                        (list (make-json-object (list (cons "text" text))))))))))
    (%lsp-notify-unlocked client "textDocument/didChange" params
                          :cancellation-token cancellation-token
                          :timeout timeout)
    (let ((updated (list :uri (getf entry :uri)
                         :path (getf entry :path)
                         :language-id (getf entry :language-id)
                         :version version
                         :text text)))
      (setf (gethash (getf entry :uri) (%lsp-client-open-documents client)) updated)
      updated)))

(defun %lsp-send-did-close-unlocked (client entry &key cancellation-token timeout)
  (%lsp-notify-unlocked
   client "textDocument/didClose"
   (make-json-object
    (list (cons "textDocument"
                (make-json-object (list (cons "uri" (getf entry :uri)))))))
   :cancellation-token cancellation-token
   :timeout timeout)
  (remhash (getf entry :uri) (%lsp-client-open-documents client)))

(defun lsp-client-did-open (client path &key text language-id version
                                          cancellation-token timeout)
  "Send textDocument/didOpen for PATH and remember the open document."
  (check-type client <lsp-client>)
  (let* ((canonical (%canonical-existing-file path "LSP document"))
         (config (%lsp-client-config client))
         (uri (%pathname->file-uri canonical))
         (language (or language-id (lsp-server-config-language-id config)))
         (content (%lsp-check-text-bytes (or text (%lsp-read-source-text canonical))
                                         "LSP document text"))
         (document-version (or version 0)))
    (unless (and (stringp language) (plusp (length language)))
      (%data-error "LSP document languageId must be a non-empty string."))
    (unless (and (integerp document-version) (>= document-version 0))
      (%data-error "LSP document version must be a nonnegative integer."))
    (unless (lsp-client-initialized-p client)
      (lsp-client-initialize client))
    (%with-lsp-client-lock (client)
      (%with-lsp-errors (client)
        (%lsp-ensure-initialized client)
        (when (nth-value 1 (gethash uri (%lsp-client-open-documents client)))
          (error 'lsp-protocol-error
                 :server-id (%lsp-server-id client)
                 :reason (format nil "LSP document ~A is already open." uri)))
        (%lsp-document-summary
         (%lsp-send-did-open-unlocked client canonical uri language content
                                      document-version cancellation-token timeout))))))

(defun lsp-client-did-change (client path &key text version
                                             cancellation-token timeout)
  "Send full-text textDocument/didChange for an open PATH."
  (check-type client <lsp-client>)
  (unless (lsp-client-initialized-p client)
    (lsp-client-initialize client))
  (let* ((canonical (%canonical-existing-file path "LSP document"))
         (uri (%pathname->file-uri canonical))
         (content (%lsp-check-text-bytes (or text (%lsp-read-source-text canonical))
                                         "LSP document text")))
    (%with-lsp-client-lock (client)
      (%with-lsp-errors (client)
        (%lsp-ensure-initialized client)
        (multiple-value-bind (entry present-p)
            (gethash uri (%lsp-client-open-documents client))
          (unless present-p
            (error 'lsp-protocol-error
                   :server-id (%lsp-server-id client)
                   :reason (format nil "LSP document ~A is not open." uri)))
          (let ((next-version (or version (1+ (getf entry :version)))))
            (unless (and (integerp next-version)
                         (> next-version (getf entry :version)))
              (%data-error "LSP document version must increase (current ~D, got ~S)."
                           (getf entry :version) next-version))
            (%lsp-document-summary
             (%lsp-send-did-change-unlocked client entry content next-version
                                           cancellation-token timeout))))))))

(defun lsp-client-did-close (client path &key cancellation-token timeout)
  "Send textDocument/didClose for PATH when open."
  (check-type client <lsp-client>)
  (let* ((canonical (%canonical-existing-file path "LSP document"))
         (uri (%pathname->file-uri canonical)))
    (%with-lsp-client-lock (client)
      (%with-lsp-errors (client)
        (multiple-value-bind (entry present-p)
            (gethash uri (%lsp-client-open-documents client))
          (if present-p
              (progn
                (%lsp-send-did-close-unlocked client entry
                                              :cancellation-token cancellation-token
                                              :timeout timeout)
                (list :uri uri :path (namestring canonical) :open nil))
              (list :uri uri :path (namestring canonical) :open nil)))))))

(defun lsp-client-open-documents (client)
  "Return sorted summaries of documents currently synchronized with CLIENT."
  (check-type client <lsp-client>)
  (%with-lsp-client-lock (client)
    (let ((entries '()))
      (maphash (lambda (uri entry)
                 (declare (ignore uri))
                 (push (%lsp-document-summary entry) entries))
               (%lsp-client-open-documents client))
      (sort entries #'string< :key (lambda (entry) (getf entry :uri))))))

(defun lsp-client-sync-document (client path text &key cancellation-token timeout)
  "Open or update PATH on CLIENT so the server sees TEXT."
  (check-type client <lsp-client>)
  (let* ((canonical (%canonical-existing-file path "LSP document"))
         (uri (%pathname->file-uri canonical))
         (content (%lsp-check-text-bytes text "LSP document text")))
    (unless (lsp-client-initialized-p client)
      (lsp-client-initialize client))
    (%with-lsp-client-lock (client)
      (%with-lsp-errors (client)
        (%lsp-ensure-initialized client)
        (multiple-value-bind (entry present-p)
            (gethash uri (%lsp-client-open-documents client))
          (cond
            ((not present-p)
             (%lsp-document-summary
              (%lsp-send-did-open-unlocked
               client canonical uri
               (lsp-server-config-language-id (%lsp-client-config client))
               content 0 cancellation-token timeout)))
            ((string= (getf entry :text) content)
             (%lsp-document-summary entry))
            (t
             (%lsp-document-summary
              (%lsp-send-did-change-unlocked
               client entry content (1+ (getf entry :version))
               cancellation-token timeout)))))))))

(defun %lsp-client-document-version (client path)
  (let* ((canonical (%canonical-existing-file path "LSP document"))
         (uri (%pathname->file-uri canonical))
         (entry (gethash uri (%lsp-client-open-documents client))))
    (and entry (getf entry :version))))

;;; Positions and text edits

(defun %lsp-range-start-end (value context)
  (%json-object value context)
  (let* ((start (%json-object (json-object-get value "start" nil)
                              (format nil "~A start" context)))
         (end (%json-object (json-object-get value "end" nil)
                            (format nil "~A end" context)))
         (start-line (json-object-get start "line" nil))
         (start-character (json-object-get start "character" nil))
         (end-line (json-object-get end "line" nil))
         (end-character (json-object-get end "character" nil)))
    (dolist (pair (list (cons start-line "start line")
                        (cons start-character "start character")
                        (cons end-line "end line")
                        (cons end-character "end character")))
      (unless (and (integerp (car pair)) (>= (car pair) 0))
        (%data-error "~A ~A must be a nonnegative integer."
                     context (cdr pair))))
    (unless (or (< start-line end-line)
                (and (= start-line end-line) (<= start-character end-character)))
      (%data-error "~A start must not be after end." context))
    (list :start-line start-line
          :start-character start-character
          :end-line end-line
          :end-character end-character)))

(defun %lsp-normalize-text-edit (value context)
  (%json-object value context)
  (let ((range (%lsp-range-start-end (%json-object-required value "range" context)
                                     (format nil "~A range" context)))
        (new-text (%json-string (%json-object-required value "newText" context)
                                (format nil "~A newText" context) :allow-empty t)))
    (append (list :new-text new-text) range)))

(defun %lsp-normalize-text-edits (value context)
  (cond
    ((or (null value) (eq value :null)) '())
    ((json-array-p value)
     (let ((items (json-array-items value)))
       (when (> (length items) 10000)
         (%data-error "~A contains more than 10000 text edits." context))
       (let ((total 0))
         (loop for item in items
               for index from 0
               for edit = (%lsp-normalize-text-edit
                           item (format nil "~A ~D" context index))
               do (incf total (%utf8-length (getf edit :new-text)))
                  (when (> total +integration-max-result-bytes+)
                    (error 'lsp-payload-too-large
                           :reason (format nil "~A newText exceeds the integration limit." context)))
               collect edit))))
    (t (%data-error "~A must be an array or null." context))))

(defun %lsp-edit-json (edit)
  (make-json-object
   (list (cons "range"
               (make-json-object
                (list (cons "start"
                            (make-json-object (list (cons "line" (getf edit :start-line))
                                                    (cons "character" (getf edit :start-character)))))
                      (cons "end"
                            (make-json-object (list (cons "line" (getf edit :end-line))
                                                    (cons "character" (getf edit :end-character))))))))
         (cons "newText" (getf edit :new-text)))))

(defun %lsp-uri-to-path (uri context)
  (unless (and (stringp uri) (uiop:string-prefix-p "file://" uri))
    (error 'lsp-edit-error
           :reason (format nil "~A must use a local file:// URI, got ~S." context uri)))
  (let* ((path (%file-uri->pathname uri))
         (probe (probe-file path)))
    (unless probe
      (error 'lsp-edit-error
             :reason (format nil "LSP edit target does not exist: ~A" uri)))
    (truename probe)))

(defun %lsp-parse-edit-group (uri version edits context)
  (list :uri uri
        :path (%lsp-uri-to-path uri context)
        :version version
        :edits (%lsp-normalize-text-edits edits context)))

(defun %lsp-json-object-array (object key context)
  (let ((value (%json-object-required object key context)))
    (%json-array value (format nil "~A ~A" context key))))

(defun %lsp-parse-workspace-edit (value context)
  (cond
    ((or (null value) (eq value :null)) nil)
    ((not (json-object-p value))
     (%data-error "~A must be a WorkspaceEdit object or null." context))
    (t
     (let ((changes (json-object-get value "changes" nil))
           (document-changes (json-object-get value "documentChanges" nil))
           (groups '())
           (operations '()))
       (when changes
         (%json-object changes (format nil "~A changes" context))
         (dolist (entry (json-object-entries changes))
           (push (%lsp-parse-edit-group
                  (car entry) nil (cdr entry)
                  (format nil "~A changes[~A]" context (car entry)))
                 groups)))
       (when document-changes
         (unless (json-array-p document-changes)
           (%data-error "~A documentChanges must be an array." context))
         (dolist (item (json-array-items document-changes))
           (%json-object item (format nil "~A documentChanges item" context))
           (let ((text-document (json-object-get item "textDocument" nil))
                 (kind (json-object-get item "kind" nil)))
             (cond
               ((json-object-p text-document)
                (let ((uri (%json-string
                            (%json-object-required text-document "uri"
                                                   "LSP textDocument edit")
                            "LSP textDocument edit uri"))
                      (version (json-object-get text-document "version" nil)))
                  (when (and version (not (integerp version)))
                    (%data-error "LSP textDocument edit version must be an integer or null."))
                  (push (%lsp-parse-edit-group
                         uri version
                         (%lsp-json-object-array item "edits" context)
                         (format nil "~A textDocument edit" context))
                        groups)))
               ((stringp kind)
                (let ((uri (or (json-object-get item "uri" nil)
                               (json-object-get item "newUri" nil)
                               (json-object-get item "oldUri" nil))))
                  (unless (stringp uri)
                    (%data-error "LSP file operation ~A requires a URI." kind))
                  (push (list :kind kind
                              :uri uri
                              :old-uri (json-object-get item "oldUri" nil)
                              :new-uri (json-object-get item "newUri" nil))
                        operations)))
               (t
                (%data-error "LSP documentChanges item must be a TextDocumentEdit or resource operation."))))))
       (list :text-edits (nreverse groups)
             :file-operations (nreverse operations))))))

(defun %lsp-workspace-edit->json (edit)
  (if (null edit)
      :null
      (make-json-object
       (list
        (cons "textEdits"
              (make-json-array
               (loop for group in (getf edit :text-edits)
                     collect (make-json-object
                              (append
                               (list (cons "uri" (getf group :uri)))
                               (when (integerp (getf group :version))
                                 (list (cons "version" (getf group :version))))
                               (list (cons "edits"
                                           (make-json-array
                                            (mapcar #'%lsp-edit-json
                                                    (getf group :edits))))))))))
        (cons "fileOperations"
              (make-json-array
               (loop for operation in (getf edit :file-operations)
                     collect (make-json-object
                              (append
                               (list (cons "kind" (getf operation :kind))
                                     (cons "uri" (getf operation :uri)))
                               (when (getf operation :old-uri)
                                 (list (cons "oldUri" (getf operation :old-uri))))
                               (when (getf operation :new-uri)
                                 (list (cons "newUri" (getf operation :new-uri)))))))))))))

(defun %lsp-line-starts (text)
  (let ((starts (make-array 1 :adjustable t :fill-pointer 1 :initial-element 0))
        (index 0)
        (length (length text)))
    (loop while (< index length)
          do (let ((char (char text index)))
               (cond
                 ((char= char #\Newline)
                  (vector-push-extend (1+ index) starts)
                  (incf index))
                 ((char= char #\Return)
                  (if (and (< (1+ index) length) (char= (char text (1+ index)) #\Newline))
                      (progn (vector-push-extend (+ index 2) starts)
                             (incf index 2))
                      (progn (vector-push-extend (1+ index) starts)
                             (incf index 1))))
                 (t (incf index)))))
    starts))

(defun %lsp-line-end-index (text start)
  (let ((index start)
        (length (length text)))
    (loop while (and (< index length)
                     (not (member (char text index) '(#\Newline #\Return))))
          do (incf index))
    index))

(defun %lsp-utf16-offset-in-line (text start end character context)
  (let ((units 0)
        (index start))
    (loop while (< index end)
          do (let* ((code (char-code (char text index)))
                    (width (if (> code #xFFFF) 2 1)))
               (when (> (+ units width) character)
                 (error 'lsp-edit-error
                        :reason (format nil "~A character offset ~D splits a UTF-16 surrogate pair."
                                        context character)))
               (incf units width)
               (incf index)
               (when (= units character)
                 (return index))))
    (cond
      ((= units character) index)
      ((< units character)
       (error 'lsp-edit-error
              :reason (format nil "~A character offset ~D exceeds line length (~D UTF-16 units)."
                              context character units)))
      (t index))))

(defun %lsp-position->index (text line-starts line character context)
  (let ((count (length line-starts)))
    (unless (and (integerp line) (>= line 0) (< line count))
      (error 'lsp-edit-error
             :reason (format nil "~A line ~D is out of range (document has ~D lines)."
                             context line count)))
    (let* ((start (aref line-starts line))
           (end (%lsp-line-end-index text start)))
      (%lsp-utf16-offset-in-line text start end character context))))

(defun %lsp-apply-text-edits (text edits context)
  "Apply normalized LSP text EDITS to TEXT using UTF-16 positions."
  (let* ((line-starts (%lsp-line-starts text))
         (resolved
           (mapcar
            (lambda (edit)
              (let ((start (%lsp-position->index text line-starts
                                                 (getf edit :start-line)
                                                 (getf edit :start-character)
                                                 context))
                    (end (%lsp-position->index text line-starts
                                               (getf edit :end-line)
                                               (getf edit :end-character)
                                               context)))
                (when (> start end)
                  (error 'lsp-edit-error
                         :reason (format nil "~A edit range is inverted." context)))
                (list :start start :end end :new-text (getf edit :new-text))))
            edits))
         (sorted (sort resolved
                       (lambda (left right)
                         (or (< (getf left :start) (getf right :start))
                             (and (= (getf left :start) (getf right :start))
                                  (< (getf left :end) (getf right :end)))))))
         (result
           (with-output-to-string (output)
             (let ((cursor 0))
               (dolist (edit sorted)
                 (let ((start (getf edit :start))
                       (end (getf edit :end)))
                   (when (< start cursor)
                     (error 'lsp-edit-error
                            :reason "LSP text edits overlap."))
                   (write-string text output :start cursor :end start)
                   (write-string (getf edit :new-text) output)
                   (setf cursor end)))
               (write-string text output :start cursor)))))
    (%lsp-check-text-bytes result (format nil "~A result text" context))))

;;; Formatting, rename, code actions, and command execution

(defun %lsp-format-edits-unlocked (client path tab-size insert-spaces
                                          cancellation-token timeout)
  (let ((canonical (%canonical-existing-file path "LSP document")))
    (unless (and (integerp tab-size) (<= 1 tab-size 16))
      (%data-error "LSP format tabSize must be an integer in [1,16]."))
    (%lsp-require-capability client :formattingprovider "formattingProvider")
    (let* ((params
             (make-json-object
              (list (cons "textDocument"
                          (make-json-object (list (cons "uri" (%pathname->file-uri canonical)))))
                    (cons "options"
                          (make-json-object (list (cons "tabSize" tab-size)
                                                  (cons "insertSpaces"
                                                        (if insert-spaces :true :false))))))))
           (result (%lsp-request-unlocked client "textDocument/formatting" params
                                          :cancellation-token cancellation-token
                                          :timeout timeout)))
      (%lsp-normalize-text-edits result "LSP formatting edits"))))

(defun lsp-client-format-edits (client path tab-size insert-spaces
                                      &key cancellation-token timeout)
  "Return normalized LSP formatting text edits for PATH."
  (check-type client <lsp-client>)
  (unless (lsp-client-initialized-p client)
    (lsp-client-initialize client))
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (%lsp-format-edits-unlocked client path tab-size insert-spaces
                                  cancellation-token timeout))))

(defun lsp-client-format-document (client path &key (tab-size 2) (insert-spaces t)
                                                cancellation-token timeout)
  "Return JSON for LSP formatting edits of PATH."
  (check-type client <lsp-client>)
  (%with-lsp-errors (client)
    (let ((edits (lsp-client-format-edits client path tab-size insert-spaces
                                           :cancellation-token cancellation-token
                                           :timeout timeout)))
      (%lsp-check-result-bytes
       client
       (%encode-json
        (make-json-object
         (list (cons "edits" (make-json-array (mapcar #'%lsp-edit-json edits)))
               (cons "editCount" (length edits)))))))))

(defun %lsp-rename-edit-unlocked (client path line character new-name
                                        cancellation-token timeout)
  (let ((canonical (%canonical-existing-file path "LSP document")))
    (%lsp-require-position line character)
    (unless (and (stringp new-name) (plusp (length new-name)))
      (%data-error "LSP rename newName must be a non-empty string."))
    (when (or (> (length new-name) 1024)
              (position #\Newline new-name)
              (position #\Return new-name)
              (position #\Null new-name))
      (%data-error "LSP rename newName is invalid or too long."))
    (%lsp-require-capability client :renameprovider "renameProvider")
    (let* ((params
             (make-json-object
              (list (cons "textDocument"
                          (make-json-object (list (cons "uri" (%pathname->file-uri canonical)))))
                    (cons "position"
                          (make-json-object (list (cons "line" line)
                                                  (cons "character" character))))
                    (cons "newName" new-name))))
           (result (%lsp-request-unlocked client "textDocument/rename" params
                                          :cancellation-token cancellation-token
                                          :timeout timeout)))
      (%lsp-parse-workspace-edit result "LSP rename workspace edit"))))

(defun lsp-client-rename-edit (client path line character new-name
                                     &key cancellation-token timeout)
  "Return the parsed WorkspaceEdit for renaming the symbol at PATH POSITION."
  (check-type client <lsp-client>)
  (unless (lsp-client-initialized-p client)
    (lsp-client-initialize client))
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (%lsp-rename-edit-unlocked client path line character new-name
                                 cancellation-token timeout))))

(defun lsp-client-rename (client path line character new-name
                                &key cancellation-token timeout)
  "Return JSON for the LSP rename WorkspaceEdit at PATH POSITION."
  (check-type client <lsp-client>)
  (%with-lsp-errors (client)
    (let ((edit (lsp-client-rename-edit client path line character new-name
                                        :cancellation-token cancellation-token
                                        :timeout timeout))
          (json nil))
      (setf json (%encode-json
                  (make-json-object (list (cons "edit" (%lsp-workspace-edit->json edit))))))
      (%lsp-check-result-bytes client json))))

(defun %lsp-parse-code-action-command (value context)
  (when (and value (not (eq value :null)))
    (%json-object value context)
    (let ((title (%json-string (%json-object-required value "title" context)
                               (format nil "~A title" context)))
          (command (%json-string (%json-object-required value "command" context)
                                 (format nil "~A command" context)))
          (arguments (json-object-get value "arguments" nil)))
      (when arguments
        (%json-array arguments (format nil "~A arguments" context)))
      (make-json-object (list (cons "title" title)
                              (cons "command" command)
                              (cons "arguments" (if arguments arguments
                                                    (make-json-array nil))))))))

(defun %lsp-parse-code-action (object index)
  (let ((context (format nil "LSP code action ~D" index)))
    (%json-object object context)
    (let ((title (%json-string (%json-object-required object "title" context)
                               (format nil "~A title" context)))
          (kind (json-object-get object "kind" nil))
          (preferred (json-object-get object "isPreferred" nil))
          (disabled (json-object-get object "disabled" nil))
          (edit (json-object-get object "edit" nil))
          (command (json-object-get object "command" nil)))
      (when (and kind (not (stringp kind)))
        (%data-error "~A kind must be a string." context))
      (when (and preferred (not (member preferred '(:true :false t nil) :test #'eq)))
        (%data-error "~A isPreferred must be boolean." context))
      (when (and disabled
                 (not (or (json-object-p disabled)
                          (member disabled '(:true :false t nil) :test #'eq))))
        (%data-error "~A disabled must be boolean or a disabled object." context))
      (list :title title
            :kind kind
            :preferred-p (%json-boolean-true-p preferred)
            :disabled-p (if (json-object-p disabled) t (%json-boolean-true-p disabled))
            :edit (and edit (not (eq edit :null))
                       (%lsp-parse-workspace-edit edit (format nil "~A edit" context)))
            :command (%lsp-parse-code-action-command command
                                                     (format nil "~A command" context))))))

(defun %lsp-code-actions-unlocked (client path start-line start-character
                                          end-line end-character only
                                          cancellation-token timeout)
  (let ((canonical (%canonical-existing-file path "LSP document")))
    (dolist (pair (list (cons start-line "start_line")
                        (cons start-character "start_character")
                        (cons end-line "end_line")
                        (cons end-character "end_character")))
      (unless (and (integerp (car pair)) (>= (car pair) 0))
        (%data-error "LSP code action ~A must be a nonnegative integer." (cdr pair))))
    (%lsp-require-capability client :codeactionprovider "codeActionProvider")
    (let* ((range-object
             (make-json-object
              (list (cons "start" (make-json-object (list (cons "line" start-line)
                                                          (cons "character" start-character))))
                    (cons "end" (make-json-object (list (cons "line" end-line)
                                                        (cons "character" end-character)))))))
           (context-object (make-json-object (list (cons "diagnostics" (make-json-array nil)))))
           (params
             (make-json-object
              (append
               (list (cons "textDocument"
                           (make-json-object (list (cons "uri" (%pathname->file-uri canonical)))))
                     (cons "range" range-object)
                     (cons "context" context-object))
               (when (and only (stringp only) (plusp (length only)))
                 (list (cons "only" (make-json-array (list only))))))))
           (result (%lsp-request-unlocked client "textDocument/codeAction" params
                                          :cancellation-token cancellation-token
                                          :timeout timeout)))
      (cond
        ((or (null result) (eq result :null)) '())
        ((json-array-p result)
         (let ((items (json-array-items result)))
           (when (> (length items) 200)
             (%data-error "LSP code action result contains more than 200 actions."))
           (loop for item in items
                 for index from 0
                 collect (%lsp-parse-code-action item index))))
        (t (%data-error "LSP code action result must be an array or null."))))))

(defun lsp-client-code-actions-data (client path start-line start-character
                                           end-line end-character
                                           &key only cancellation-token timeout)
  "Return parsed LSP code actions for the given range."
  (check-type client <lsp-client>)
  (unless (lsp-client-initialized-p client)
    (lsp-client-initialize client))
  (%with-lsp-client-lock (client)
    (%with-lsp-errors (client)
      (%lsp-ensure-initialized client)
      (%lsp-code-actions-unlocked client path start-line start-character
                                  end-line end-character only
                                  cancellation-token timeout))))

(defun %lsp-code-action-json (action)
  (let ((edit (getf action :edit))
        (command (getf action :command)))
    (make-json-object
     (append
      (list (cons "title" (getf action :title))
            (cons "kind" (or (getf action :kind) :null))
            (cons "isPreferred" (if (getf action :preferred-p) :true :false))
            (cons "disabled" (if (getf action :disabled-p) :true :false))
            (cons "edit"
                  (if edit
                      (make-json-object
                       (list (cons "editCount"
                                   (loop for group in (getf edit :text-edits)
                                         sum (length (getf group :edits))))
                             (cons "files"
                                   (make-json-array
                                    (mapcar (lambda (group) (getf group :uri))
                                            (getf edit :text-edits))))
                             (cons "fileOperationCount"
                                   (length (getf edit :file-operations)))))
                      :null)))
      (list (cons "command"
                  (if command
                      (make-json-object
                       (list (cons "title" (json-object-get command "title" ""))
                             (cons "command" (json-object-get command "command" ""))
                             (cons "argumentCount"
                                   (length (json-array-items
                                            (json-object-get command "arguments"
                                                             (make-json-array nil)))))))
                      :null)))))))

(defun lsp-client-code-actions (client path start-line start-character
                                       end-line end-character
                                       &key only cancellation-token timeout)
  "Return JSON summarizing LSP code actions for the requested range."
  (check-type client <lsp-client>)
  (%with-lsp-errors (client)
    (let* ((actions (lsp-client-code-actions-data
                     client path start-line start-character end-line end-character
                     :only only
                     :cancellation-token cancellation-token
                     :timeout timeout))
           (json (%encode-json
                  (make-json-object
                   (list (cons "actions"
                               (make-json-array (mapcar #'%lsp-code-action-json actions))))))))
      (%lsp-check-result-bytes client json))))

(defun lsp-client-execute-command (client command arguments
                                          &key cancellation-token timeout
                                               apply-edit-handler)
  "Execute LSP workspace command COMMAND with JSON ARGUMENTS."
  (check-type client <lsp-client>)
  (unless (and (stringp command) (plusp (length command)))
    (%data-error "LSP command must be a non-empty string."))
  (let ((args-json
          (cond
            ((null arguments) (make-json-array nil))
            ((json-array-p arguments) arguments)
            ((listp arguments)
             (make-json-array (mapcar #'%data->json arguments)))
            (t (%data-error "LSP command arguments must be NIL, a list, or a JSON array.")))))
    (unless (lsp-client-initialized-p client)
      (lsp-client-initialize client))
    (%with-lsp-client-lock (client)
      (%with-lsp-errors (client)
        (%lsp-ensure-initialized client)
        (%lsp-require-capability client :executecommandprovider "executeCommandProvider")
        (let* ((params (make-json-object
                        (list (cons "command" command)
                              (cons "arguments" args-json))))
               (result (%lsp-request-unlocked
                        client "workspace/executeCommand" params
                        :cancellation-token cancellation-token
                        :timeout timeout
                        :apply-edit-handler apply-edit-handler)))
          (%lsp-check-result-bytes client (%encode-json result)))))))
