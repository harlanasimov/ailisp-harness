(in-package #:ailh-context)

(defun %invalid-instructions (reason)
  (error 'invalid-workspace-instructions :reason reason))

(defclass workspace-instruction ()
  ((path :initarg :path
         :reader workspace-instruction-path)
   (name :initarg :name
         :reader workspace-instruction-name)
   (content :initarg :content
            :reader workspace-instruction-content)
   (digest :initarg :digest
           :reader workspace-instruction-digest)
   (size :initarg :size
         :reader workspace-instruction-size)
   (truncated-p :initarg :truncated-p
                :initform nil
                :reader workspace-instruction-truncated-p)
   (metadata :initarg :metadata
             :initform nil
             :reader %workspace-instruction-metadata))
  (:documentation "One bounded instruction file loaded from the workspace chain."))

(defmethod initialize-instance :after ((instruction workspace-instruction) &key)
  (let ((path (workspace-instruction-path instruction))
        (name (workspace-instruction-name instruction))
        (content (workspace-instruction-content instruction))
        (digest (workspace-instruction-digest instruction))
        (size (workspace-instruction-size instruction))
        (truncated (workspace-instruction-truncated-p instruction))
        (metadata (workspace-instruction-metadata instruction)))
    (unless (%non-empty-string-p path)
      (%invalid-instructions "Workspace instruction path must be a non-empty string."))
    (unless (%non-empty-string-p name)
      (%invalid-instructions "Workspace instruction name must be a non-empty string."))
    (unless (stringp content)
      (%invalid-instructions "Workspace instruction content must be a string."))
    (unless (%non-empty-string-p digest)
      (%invalid-instructions "Workspace instruction digest must be a non-empty string."))
    (unless (and (integerp size) (>= size 0))
      (%invalid-instructions (format nil "Workspace instruction size must be non-negative, got ~S."
                                     size)))
    (unless (member truncated '(t nil))
      (%invalid-instructions "Workspace instruction truncated flag must be T or NIL."))
    (unless (%plist-p metadata)
      (%invalid-instructions "Workspace instruction metadata must be a property list."))
    (setf (slot-value instruction 'metadata) (copy-list metadata))))

(defun workspace-instruction-metadata (instruction)
  "Return a fresh copy of INSTRUCTION's metadata plist."
  (check-type instruction workspace-instruction)
  (copy-list (%workspace-instruction-metadata instruction)))

(defclass workspace-instruction-chain ()
  ((root :initarg :root
         :reader workspace-instruction-chain-root)
   (directory :initarg :directory
              :reader workspace-instruction-chain-directory)
   (instructions :initarg :instructions
                 :reader %workspace-instruction-chain-instructions)
   (digest :initarg :digest
           :reader workspace-instruction-chain-digest)
   (truncated-p :initarg :truncated-p
                :reader workspace-instruction-chain-truncated-p))
  (:documentation "Ordered root-to-target workspace instruction chain with a content digest."))

(defun workspace-instruction-chain-instructions (chain)
  "Return CHAIN's instructions as a fresh list."
  (check-type chain workspace-instruction-chain)
  (copy-list (%workspace-instruction-chain-instructions chain)))

(defun %instruction-directory (path description)
  (handler-case
      (let ((truename (truename path)))
        (unless (uiop:directory-pathname-p truename)
          (%invalid-instructions (format nil "~A ~S is not a directory." description path)))
        (uiop:ensure-directory-pathname truename))
    (invalid-workspace-instructions (condition) (error condition))
    (error (condition)
      (%invalid-instructions (format nil "Could not resolve ~A ~S: ~A"
                                     description path condition)))))

(defun %validate-instruction-filenames (filenames)
  (unless (and (%proper-list-p filenames) filenames)
    (%invalid-instructions
     (format nil "Instruction filenames must be a non-empty list, got ~S." filenames)))
  (dolist (filename filenames)
    (unless (and (%non-empty-string-p filename)
                 (not (find #\/ filename))
                 (not (find #\\ filename))
                 (not (string= "." filename))
                 (not (string= ".." filename)))
      (%invalid-instructions
       (format nil "Instruction filename must be a simple non-empty name, got ~S." filename))))
  (copy-list filenames))

(defun %read-bounded-instruction (pathname max-bytes)
  (handler-case
      (with-open-file (stream pathname
                              :direction :input
                              :external-format :utf-8)
        (let ((characters '())
              (count 0))
          (loop while (< count max-bytes)
                for character = (read-char stream nil nil)
                while character
                do (push character characters)
                   (incf count))
          (let ((extra (when (= count max-bytes)
                         (not (null (read-char stream nil nil))))))
            (multiple-value-bind (text cut)
                (%truncate-utf8-string (coerce (nreverse characters) 'string) max-bytes)
              (values text (%utf8-octet-length text) (or extra cut))))))
    (error (condition)
      (%invalid-instructions
       (format nil "Could not read instruction file ~A: ~A" pathname condition)))))

(defun %workspace-directory-chain (root directory)
  (let ((directories '())
        (current directory)
        (root-string (namestring root)))
    (loop
      (unless (%pathname-inside-root-p current root)
        (%invalid-instructions
         (format nil "Directory ~A is outside workspace root ~A." current root)))
      (setf directories (cons current directories))
      (when (string= (namestring current) root-string)
        (return directories))
      (let ((parent (uiop:pathname-parent-directory-pathname current)))
        (when (or (null parent)
                  (string= (namestring parent) (namestring current)))
          (%invalid-instructions
           (format nil "Could not walk directory chain from ~A to root ~A."
                   directory root)))
        (setf current parent)))))

(defun load-workspace-instruction-chain
    (root &key directory
                (filenames '("AGENTS.md" "AGENTS.txt" "AGENTS.lisp"))
                (max-file-bytes 16384)
                (max-total-bytes 65536))
  "Load the instruction chain from ROOT down to DIRECTORY.

Files are read root-first in FILENAMES order within each directory. Reading is
bounded by MAX-FILE-BYTES and MAX-TOTAL-BYTES; truncated content is marked.
Canonical paths and symlink targets must remain inside ROOT."
  (unless (and (integerp max-file-bytes) (plusp max-file-bytes))
    (%invalid-instructions (format nil "Max file bytes must be a positive integer, got ~S."
                                   max-file-bytes)))
  (unless (and (integerp max-total-bytes) (plusp max-total-bytes))
    (%invalid-instructions (format nil "Max total bytes must be a positive integer, got ~S."
                                   max-total-bytes)))
  (let* ((filenames (%validate-instruction-filenames filenames))
         (canonical-root (%instruction-directory root "Workspace root"))
         (canonical-directory
           (%instruction-directory (or directory canonical-root)
                                   "Instruction directory")))
    (let ((instructions '())
          (remaining max-total-bytes)
          (truncated-p nil))
      (dolist (dir (%workspace-directory-chain canonical-root canonical-directory))
        (dolist (filename filenames)
          (let ((candidate (merge-pathnames filename dir)))
            (when (probe-file candidate)
              (handler-case
                  (let ((file (truename candidate)))
                    (unless (or (uiop:directory-pathname-p file)
                                (not (probe-file file)))
                      (unless (%pathname-inside-root-p file canonical-root)
                        (%invalid-instructions
                         (format nil "Instruction file ~A resolves outside workspace root ~A."
                                 candidate canonical-root)))
                      (if (zerop remaining)
                          (setf truncated-p t)
                          (let ((limit (min max-file-bytes remaining)))
                          (multiple-value-bind (content bytes file-truncated-p)
                              (%read-bounded-instruction file limit)
                            (let* ((instruction-truncated-p file-truncated-p)
                                   (digest (%context-digest
                                            (list :name filename
                                                  :path (namestring file)
                                                  :content content
                                                  :truncated-p instruction-truncated-p)))
                                   (instruction
                                     (make-instance 'workspace-instruction
                                                    :path (namestring file)
                                                    :name filename
                                                    :content content
                                                    :digest digest
                                                    :size bytes
                                                    :truncated-p instruction-truncated-p
                                                    :metadata (list :root (namestring canonical-root)
                                                                    :directory (namestring dir)))))
                              (setf instructions (append instructions (list instruction))
                                    remaining (- remaining bytes)
                                    truncated-p (or truncated-p instruction-truncated-p))))))))
                (error (condition)
                  (%invalid-instructions
                   (format nil "Could not load instruction file ~A: ~A"
                           candidate condition))))))))
      (let* ((digest (%context-digest
                      (mapcar (lambda (instruction)
                                (list :path (workspace-instruction-path instruction)
                                      :digest (workspace-instruction-digest instruction)
                                      :truncated-p (workspace-instruction-truncated-p instruction)))
                              instructions))))
        (make-instance 'workspace-instruction-chain
                       :root canonical-root
                       :directory canonical-directory
                       :instructions instructions
                       :digest digest
                       :truncated-p truncated-p)))))

(defun workspace-instruction-message (instruction &key (role :developer))
  "Create a sourced message for INSTRUCTION with ROLE (:SYSTEM, :DEVELOPER, or :USER)."
  (check-type instruction workspace-instruction)
  (unless (member role '(:system :developer :user) :test #'eq)
    (error 'invalid-workspace-instructions
           :reason (format nil "Instruction message role must be :SYSTEM, :DEVELOPER, or :USER, got ~S."
                           role)))
  (let ((content
          (format nil "Workspace instructions from ~A (~A, digest ~A~A):~%~A"
                  (workspace-instruction-name instruction)
                  (workspace-instruction-path instruction)
                  (workspace-instruction-digest instruction)
                  (if (workspace-instruction-truncated-p instruction)
                      ", truncated"
                      "")
                  (workspace-instruction-content instruction))))
    (make-message role content)))

(defun record-instruction-chain (log chain &key (role :developer))
  "Append sourced INSTRUCTION-EVENTs for CHAIN to LOG and return them."
  (check-type log agent-runtime-log)
  (check-type chain workspace-instruction-chain)
  (let ((events '()))
    (dolist (instruction (%workspace-instruction-chain-instructions chain))
      (let ((event
              (agent-runtime-append-instruction-event
               log
               :source (workspace-instruction-path instruction)
               :digest (workspace-instruction-digest instruction)
               :message (workspace-instruction-message instruction :role role)
               :truncated-p (workspace-instruction-truncated-p instruction)
               :metadata (list :name (workspace-instruction-name instruction)
                               :size (workspace-instruction-size instruction)))))
        (setf events (append events (list event)))))
    events))

(defclass workspace-instruction-loader ()
  ((root :initarg :root
         :reader workspace-instruction-loader-root)
   (directory :initarg :directory
              :initform nil
              :reader workspace-instruction-loader-directory)
   (filenames :initarg :filenames
              :reader workspace-instruction-loader-filenames)
   (max-file-bytes :initarg :max-file-bytes
                   :reader workspace-instruction-loader-max-file-bytes)
   (max-total-bytes :initarg :max-total-bytes
                    :reader workspace-instruction-loader-max-total-bytes)
   (role :initarg :role
         :reader workspace-instruction-loader-role)
   (last-chain :initform nil
               :accessor %workspace-instruction-loader-last-chain))
  (:documentation "Refreshable workspace instruction loader tracking its last chain digest."))

(defun make-workspace-instruction-loader
    (&key root directory
          (filenames '("AGENTS.md" "AGENTS.txt" "AGENTS.lisp"))
          (max-file-bytes 16384)
          (max-total-bytes 65536)
          (role :developer))
  "Create a WORKSPACE-INSTRUCTION-LOADER."
  (unless (member role '(:system :developer :user) :test #'eq)
    (%invalid-instructions
     (format nil "Instruction role must be :SYSTEM, :DEVELOPER, or :USER, got ~S." role)))
  (let* ((canonical-root (%instruction-directory root "Workspace root"))
         (canonical-directory
           (%instruction-directory (or directory canonical-root)
                                   "Instruction directory")))
    (make-instance 'workspace-instruction-loader
                   :root canonical-root
                   :directory canonical-directory
                   :filenames (%validate-instruction-filenames filenames)
                   :max-file-bytes max-file-bytes
                   :max-total-bytes max-total-bytes
                   :role role)))

(defun workspace-instruction-loader-last-chain (loader)
  "Return LOADER's most recently loaded chain, or NIL."
  (check-type loader workspace-instruction-loader)
  (%workspace-instruction-loader-last-chain loader))

(defun refresh-workspace-instructions (loader)
  "Reload LOADER's chain and return (values chain changed-p)."
  (check-type loader workspace-instruction-loader)
  (let* ((chain (load-workspace-instruction-chain
                 (workspace-instruction-loader-root loader)
                 :directory (workspace-instruction-loader-directory loader)
                 :filenames (workspace-instruction-loader-filenames loader)
                 :max-file-bytes (workspace-instruction-loader-max-file-bytes loader)
                 :max-total-bytes (workspace-instruction-loader-max-total-bytes loader)))
         (previous (%workspace-instruction-loader-last-chain loader))
         (changed-p (or (null previous)
                        (not (string= (workspace-instruction-chain-digest previous)
                                      (workspace-instruction-chain-digest chain))))))
    (setf (%workspace-instruction-loader-last-chain loader) chain)
    (values chain changed-p)))

(defun %active-instruction-sequences (log)
  (let ((superseded '())
        (active (make-hash-table :test #'equal))
        (order '()))
    (dolist (event (agent-runtime-log-events log))
      (when (eq :instruction (agent-runtime-event-type event))
        (setf superseded
              (append superseded
                      (agent-runtime-event-instruction-supersedes event)))))
    (dolist (event (agent-runtime-log-events log))
      (when (and (eq :instruction (agent-runtime-event-type event))
                 (not (member (agent-runtime-event-sequence event)
                              superseded :test #'=)))
        (let ((source (agent-runtime-event-instruction-source event)))
          (unless (nth-value 1 (gethash source active))
            (setf order (append order (list source))))
          (setf (gethash source active)
                (append (gethash source active)
                        (list (list :sequence (agent-runtime-event-sequence event)
                                    :digest (agent-runtime-event-instruction-digest event))))))))
    (values active order)))

(defun sync-workspace-instructions (loader log)
  "Refresh LOADER and append durable instruction updates to LOG.

Only changed instruction sources produce new events. Each replacement event
supersedes prior active events for that source; disappeared sources receive a
retirement instruction event that supersedes their prior active messages.
Returns the newly appended INSTRUCTION-EVENT list."
  (check-type log agent-runtime-log)
  (check-type loader workspace-instruction-loader)
  (multiple-value-bind (chain changed-p)
      (refresh-workspace-instructions loader)
    (declare (ignore changed-p))
    (multiple-value-bind (active active-order) (%active-instruction-sequences log)
      (let ((instructions (%workspace-instruction-chain-instructions chain))
            (seen (make-hash-table :test #'equal))
            (events '())
            (role (workspace-instruction-loader-role loader)))
        (dolist (instruction instructions)
          (let* ((source (workspace-instruction-path instruction))
                 (entries (gethash source active))
                 (latest-digest (and entries (getf (car (last entries)) :digest))))
            (setf (gethash source seen) t)
            (unless (and latest-digest
                         (string= latest-digest (workspace-instruction-digest instruction)))
              (let ((event
                      (agent-runtime-append-instruction-event
                       log
                       :source source
                       :digest (workspace-instruction-digest instruction)
                       :message (workspace-instruction-message instruction :role role)
                       :truncated-p (workspace-instruction-truncated-p instruction)
                       :supersedes (mapcar (lambda (entry) (getf entry :sequence))
                                           entries)
                       :metadata (list :name (workspace-instruction-name instruction)
                                       :size (workspace-instruction-size instruction)))))
                (setf events (append events (list event)))))))
        (dolist (source active-order)
          (unless (gethash source seen)
            (let ((entries (gethash source active)))
              (let ((event
                      (agent-runtime-append-instruction-event
                       log
                       :source source
                       :digest (%context-digest (list :retired source))
                       :message (make-message
                                 role
                                 (format nil "Workspace instructions from ~A are no longer present and were retired."
                                         source))
                       :truncated-p nil
                       :supersedes (mapcar (lambda (entry) (getf entry :sequence))
                                           entries)
                       :metadata (list :retired-p t))))
                (setf events (append events (list event)))))))
        events))))
