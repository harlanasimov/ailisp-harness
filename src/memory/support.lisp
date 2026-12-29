(in-package #:ailh-memory)

(defparameter +memory-types+
  '(:working :episodic :semantic :procedural :relational :artifact))

(defparameter +memory-scope-types+
  '(:tenant :user :agent :session :task :project :team :runtime :global))

(defparameter +memory-statuses+
  '(:candidate :validating :rejected :validated :persisted :indexing
    :index-failed :retrying :active :superseded :expired :deletion-pending
    :deleted))

(defparameter +memory-terminal-statuses+
  '(:rejected :superseded :expired :deleted))

(defparameter +memory-transition-table+
  '((:candidate :validating)
    (:candidate :rejected)
    (:validating :validated)
    (:validating :rejected)
    (:validating :retrying)
    (:validated :persisted)
    (:validated :rejected)
    (:validated :retrying)
    (:persisted :indexing)
    (:persisted :active)
    (:persisted :superseded)
    (:persisted :expired)
    (:persisted :deletion-pending)
    (:indexing :active)
    (:indexing :index-failed)
    (:index-failed :retrying)
    (:index-failed :indexing)
    (:index-failed :deletion-pending)
    (:retrying :indexing)
    (:retrying :persisted)
    (:retrying :index-failed)
    (:active :superseded)
    (:active :expired)
    (:active :deletion-pending)
    (:expired :deletion-pending)
    (:deletion-pending :deleted)))

(defparameter +memory-source-types+
  '(:user-statement :agent-observation :tool-result :external-document
    :database-record :model-inference :human-verified :system-generated))

(defparameter +memory-verification-statuses+
  '(:unverified :partially-verified :verified :disputed :rejected))

(defparameter +memory-sensitivity-levels+
  '(:public :internal :confidential :restricted))

(defparameter +memory-access-actions+
  '(:memory-read :memory-query :memory-write :memory-update :memory-delete
    :memory-consolidate :memory-share :memory-admin :graph-read :graph-write))

(defparameter +memory-retrieval-modes+
  '(:keyword :semantic :hybrid :episodic :graph :exact :auto))

(defparameter +memory-relation-types+
  '(:contains :depends-on :uses :created-by :owned-by :related-to :implements
    :derived-from :contradicts :supersedes :participated-in :belongs-to
    :references :produced-by))

(defparameter +memory-consolidation-strategies+
  '(:conservative :balanced :aggressive))

(defparameter +memory-event-types+
  '(:memory/created
    :memory/validated
    :memory/persisted
    :memory/indexing-started
    :memory/indexing-completed
    :memory/indexing-failed
    :memory/activated
    :memory/updated
    :memory/superseded
    :memory/expired
    :memory/deleted
    :memory/accessed
    :memory/search-executed
    :memory/shared
    :memory/access-revoked
    :memory/consolidation-started
    :memory/consolidation-completed
    :memory/fact-extracted
    :memory/conflict-detected
    :memory/summary-created
    :episode/created
    :entity/created
    :entity/updated
    :entity/deleted
    :relation/created
    :relation/deleted
    :memory/access-denied
    :memory/policy-denied))

(defparameter +memory-service-contract-version+ "1.0")

(defun %proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (error () nil))))

(defun %plist-p (value)
  (and (%proper-list-p value) (evenp (length value))))

(defun %safe-value-p (value &optional (depth 0))
  (and (< depth 24)
       (cond
         ((or (null value) (keywordp value) (numberp value) (characterp value)
              (stringp value) (pathnamep value))
          t)
         ((symbolp value) t)
         ((consp value)
          (and (%proper-list-p value)
               (<= (length value) 10000)
               (every (lambda (item) (%safe-value-p item (1+ depth))) value)))
         (t nil))))

(defun %copy-safe-data (value)
  (cond
    ((or (stringp value) (pathnamep value)) (copy-seq value))
    ((consp value) (mapcar #'%copy-safe-data value))
    (t value)))

(defun %require-safe-data (value &key (what "memory data") reason)
  (unless (%safe-value-p value)
    (error 'memory-unsafe-data
           :reason (or reason
                       (format nil "~A must contain only safe bounded values, got ~S."
                               what value))))
  (%copy-safe-data value))

(defun %identifier-p (value)
  (or (and (stringp value) (plusp (length value)))
      (and (symbolp value) value (not (keywordp value)))))

(defun %identifier= (left right)
  (and left right
       (string= (string left) (string right))))

(defun %validate-identifier (value &key (what "identifier") (condition 'memory-validation-failed)
                                     action memory-id scope-id tenant-id principal-id)
  (unless (%identifier-p value)
    (error condition
           :reason (format nil "~A must be a non-empty string or symbol, got ~S."
                           what value)
           :action action :memory-id memory-id :scope-id scope-id
           :tenant-id tenant-id :principal-id principal-id))
  value)

(defun %ensure-proper-plist (value &key (what "metadata") reason)
  (unless (%plist-p value)
    (error 'memory-validation-failed
           :reason (or reason (format nil "~A must be a proper plist, got ~S."
                                      what value))))
  (%require-safe-data value :what what))

(defun %keyword (value &optional default)
  (cond
    ((keywordp value) value)
    ((and (symbolp value) value) (intern (string-upcase (symbol-name value)) :keyword))
    ((stringp value)
     (and (plusp (length value))
          (intern (string-upcase (substitute #\- #\_ value)) :keyword)))
    (t default)))

(defun %validate-keyword (value allowed &key (what "value") (condition 'memory-validation-failed)
                                        action memory-id scope-id tenant-id principal-id)
  (let ((keyword (%keyword value)))
    (unless (member keyword allowed :test #'eq)
      (error condition
             :reason (format nil "~A must be one of ~{~S~^, ~}, got ~S."
                             what allowed value)
             :action action :memory-id memory-id :scope-id scope-id
             :tenant-id tenant-id :principal-id principal-id))
    keyword))

(defun %validate-string (value &key (what "value") (allow-empty-p nil)
                                   (condition 'memory-validation-failed)
                                   action memory-id scope-id tenant-id principal-id)
  (unless (and (stringp value)
               (or allow-empty-p (plusp (length value)))
               (%safe-value-p value))
    (error condition
           :reason (format nil "~A must be ~A string, got ~S."
                           what (if allow-empty-p "a" "a non-empty") value)
           :action action :memory-id memory-id :scope-id scope-id
           :tenant-id tenant-id :principal-id principal-id))
  value)

(defun %validate-non-negative (value &key (what "value"))
  (unless (and (realp value) (>= value 0))
    (error 'memory-validation-failed
           :reason (format nil "~A must be a non-negative number, got ~S." what value)))
  value)

(defun %validate-confidence (value &key (what "confidence"))
  (unless (and (realp value) (<= 0 value 1))
    (error 'memory-validation-failed
           :reason (format nil "~A must be between 0 and 1, got ~S." what value)))
  value)

(defun %memory-type-p (value)
  (member value +memory-types+ :test #'eq))

(defun memory-type-p (value)
  "Return true when VALUE is a supported RFC-0013 memory type keyword."
  (and (%memory-type-p value) t))

(defun memory-scope-type-p (value)
  (and (member value +memory-scope-types+ :test #'eq) t))

(defun memory-status-p (value)
  (and (member value +memory-statuses+ :test #'eq) t))

(defun memory-terminal-status-p (value)
  (and (member value +memory-terminal-statuses+ :test #'eq) t))

(defun memory-source-type-p (value)
  (and (member value +memory-source-types+ :test #'eq) t))

(defun memory-verification-status-p (value)
  (and (member value +memory-verification-statuses+ :test #'eq) t))

(defun memory-sensitivity-level-p (value)
  (and (member value +memory-sensitivity-levels+ :test #'eq) t))

(defun memory-access-action-p (value)
  (and (member value +memory-access-actions+ :test #'eq) t))

(defun memory-retrieval-mode-p (value)
  (and (member value +memory-retrieval-modes+ :test #'eq) t))

(defun memory-relation-type-p (value)
  (and (member value +memory-relation-types+ :test #'eq) t))

(defun memory-consolidation-strategy-p (value)
  (and (member value +memory-consolidation-strategies+ :test #'eq) t))

(defun valid-memory-transition-p (from to)
  "Return true when the lifecycle transition FROM -> TO is allowed."
  (and (member (list from to) +memory-transition-table+ :test #'equal) t))

(defun memory-transition-reason (from to)
  "Return NIL when FROM -> TO is valid, otherwise a human-readable reason."
  (if (valid-memory-transition-p from to)
      nil
      (format nil "Memory transition ~S -> ~S is not allowed." from to)))

(defun %memory-now ()
  (platform-universal-time))

(defun %memory-id-string (value)
  (and value (string value)))

(defun %memory-join-ids (ids)
  (format nil "~{~A~^,~}" (mapcar #'%memory-id-string ids)))

(defun %find-substring (needle haystack)
  (let ((needle-length (length needle))
        (haystack-length (length haystack)))
    (when (and (<= needle-length haystack-length)
               (plusp needle-length))
      (loop for start from 0 to (- haystack-length needle-length)
            when (string= needle haystack :start1 0 :end1 needle-length
                          :start2 start :end2 (+ start needle-length))
              return start))))

(defparameter +memory-secret-markers+
  '("api_key=" "api_key:" "api-key=" "api-key:" "apikey=" "apikey:"
    "password=" "password:" "passwd=" "passwd:" "secret=" "secret:"
    "client_secret=" "client_secret:" "access_token=" "access_token:"
    "refresh_token=" "refresh_token:" "auth_token=" "auth_token:"
    "token=" "token:" "authorization: bearer" "bearer "
    "sk-" "ghp_" "gho_" "xoxb-" "akia" "-----begin"))

(defun memory-secret-content-p (value)
  "Return true when VALUE contains credential-like secret markers."
  (let* ((text (%memory-content-text value))
         (lower (string-downcase text)))
    (some (lambda (marker)
            (not (null (%find-substring marker lower))))
          +memory-secret-markers+)))

(defun memory-sensitive-content-p (value)
  "Return true when VALUE should be treated as sensitive content."
  (or (memory-secret-content-p value)
      (let ((lower (string-downcase (%memory-content-text value))))
        (some (lambda (marker)
                (not (null (%find-substring marker lower))))
              '("private key" "credit card" "social security" "ssn:")))))

(defun redact-memory-content (value)
  "Return a redacted copy of VALUE with sensitive content removed."
  (if (memory-sensitive-content-p value)
      "[REDACTED]"
      (if (stringp value) (copy-seq value) (%copy-safe-data value))))

(defun %memory-content-text (content)
  (cond
    ((stringp content) content)
    ((null content) "")
    ((symbolp content) (symbol-name content))
    ((numberp content) (princ-to-string content))
    ((characterp content) (string content))
    ((%safe-value-p content) (format nil "~{~A~^ ~}" (flatten-content content)))
    (t "")))

(defun flatten-content (value)
  (cond
    ((null value) nil)
    ((stringp value) (list value))
    ((symbolp value) (list (symbol-name value)))
    ((numberp value) (list (princ-to-string value)))
    ((consp value) (mapcan #'flatten-content value))
    (t nil)))

(defun memory-content-text (value)
  "Return a deterministic text projection of memory content VALUE."
  (%memory-content-text value))

(defun %normalize-text (value)
  (string-downcase
   (string-trim '(#\Space #\Tab #\Newline #\Return)
                (%memory-content-text value))))

(defun %tokenize (text)
  (let ((tokens '())
        (current '()))
    (flet ((flush ()
             (when current
               (push (coerce (nreverse current) 'string) tokens)
               (setf current nil))))
      (loop for character across (string-downcase (%memory-content-text text))
            do (if (or (alphanumericp character) (char= character #\_)
                       (char= character #\-))
                   (push character current)
                   (flush)))
      (flush))
    (nreverse tokens)))

(defun %default-token-count (text)
  (max 0 (length (%tokenize text))))

(defun %safe-memory-content-p (value)
  (or (stringp value)
      (%safe-value-p value)))

(defun %memory-content-format-p (value)
  (member value '(:text :markdown :json :plist :structured :blob-reference)
          :test #'eq))

(defun %memory-digest (&rest parts)
  (content-digest
   (format nil "~{~A~^|~}"
           (mapcar (lambda (part)
                     (cond
                       ((stringp part) part)
                       ((keywordp part) (symbol-name part))
                       ((symbolp part) (symbol-name part))
                       ((numberp part) (princ-to-string part))
                       (t (format nil "~S" part))))
                   parts))))
