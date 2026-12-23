(in-package #:ailh-execution-adapters)

;;; Browser adapter protocol

(defclass browser-adapter ()
  ()
  (:documentation "Pluggable browser automation adapter protocol.

Implementations receive explicit session ids and return bounded strings or
plists. The default adapter is disabled and fails closed; external browser
runtimes should be injected through MAKE-RUNTIME/MAKE-ADVANCED-EXECUTION."))

(defgeneric browser-adapter-name (adapter)
  (:documentation "Return a stable keyword/name for ADAPTER."))
(defgeneric browser-adapter-available-p (adapter)
  (:documentation "Return true when ADAPTER can accept browser operations."))
(defgeneric browser-adapter-open (adapter url)
  (:documentation "Open a browser session for URL and return a session id string."))
(defgeneric browser-adapter-navigate (adapter session-id url)
  (:documentation "Navigate SESSION-ID to URL."))
(defgeneric browser-adapter-snapshot (adapter session-id)
  (:documentation "Return a bounded textual snapshot of SESSION-ID."))
(defgeneric browser-adapter-click (adapter session-id selector)
  (:documentation "Click SELECTOR in SESSION-ID."))
(defgeneric browser-adapter-type (adapter session-id selector text)
  (:documentation "Type TEXT into SELECTOR in SESSION-ID."))
(defgeneric browser-adapter-screenshot (adapter session-id)
  (:documentation "Capture a bounded screenshot descriptor for SESSION-ID."))
(defgeneric browser-adapter-close (adapter session-id)
  (:documentation "Close SESSION-ID."))

(defmethod browser-adapter-name ((adapter browser-adapter))
  (declare (ignore adapter))
  :disabled)

(defmethod browser-adapter-available-p ((adapter browser-adapter))
  (declare (ignore adapter))
  nil)

(defmethod browser-adapter-open ((adapter browser-adapter) url)
  (declare (ignore url))
  (error 'browser-adapter-unavailable
         :reason (format nil "Browser adapter ~S is not available; inject a browser adapter."
                         (browser-adapter-name adapter))))

(defmethod browser-adapter-navigate ((adapter browser-adapter) session-id url)
  (declare (ignore session-id url))
  (error 'browser-adapter-unavailable
         :reason (format nil "Browser adapter ~S is not available; inject a browser adapter."
                         (browser-adapter-name adapter))))

(defmethod browser-adapter-snapshot ((adapter browser-adapter) session-id)
  (declare (ignore session-id))
  (error 'browser-adapter-unavailable
         :reason (format nil "Browser adapter ~S is not available; inject a browser adapter."
                         (browser-adapter-name adapter))))

(defmethod browser-adapter-click ((adapter browser-adapter) session-id selector)
  (declare (ignore session-id selector))
  (error 'browser-adapter-unavailable
         :reason (format nil "Browser adapter ~S is not available; inject a browser adapter."
                         (browser-adapter-name adapter))))

(defmethod browser-adapter-type ((adapter browser-adapter) session-id selector text)
  (declare (ignore session-id selector text))
  (error 'browser-adapter-unavailable
         :reason (format nil "Browser adapter ~S is not available; inject a browser adapter."
                         (browser-adapter-name adapter))))

(defmethod browser-adapter-screenshot ((adapter browser-adapter) session-id)
  (declare (ignore session-id))
  (error 'browser-adapter-unavailable
         :reason (format nil "Browser adapter ~S is not available; inject a browser adapter."
                         (browser-adapter-name adapter))))

(defmethod browser-adapter-close ((adapter browser-adapter) session-id)
  (declare (ignore session-id))
  (error 'browser-adapter-unavailable
         :reason (format nil "Browser adapter ~S is not available; inject a browser adapter."
                         (browser-adapter-name adapter))))

(defclass disabled-browser-adapter (browser-adapter)
  ((name :initarg :name :initform :disabled :reader %adapter-name)
   (reason :initarg :reason :initform "Browser adapter is disabled."
           :reader %adapter-reason))
  (:documentation "Fail-closed browser adapter that rejects every operation."))

(defmethod browser-adapter-name ((adapter disabled-browser-adapter))
  (%adapter-name adapter))

(defmethod browser-adapter-open ((adapter disabled-browser-adapter) url)
  (declare (ignore url))
  (error 'browser-adapter-unavailable
         :reason (format nil "Browser adapter ~S is unavailable: ~A"
                         (%adapter-name adapter) (%adapter-reason adapter))))

(defclass function-browser-adapter (browser-adapter)
  ((name :initarg :name :initform :function :reader %adapter-name)
   (functions :initarg :functions :initform '() :reader %adapter-functions))
  (:documentation "Browser adapter delegating actions to a function plist."))

(defmethod browser-adapter-name ((adapter function-browser-adapter))
  (%adapter-name adapter))

(defmethod browser-adapter-available-p ((adapter function-browser-adapter))
  (declare (ignore adapter))
  t)

(defun %function-adapter-call (functions action arguments)
  (let ((function (getf functions action)))
    (unless (functionp function)
      (error 'browser-adapter-error
             :reason (format nil "Browser adapter does not implement action ~S." action)))
    (funcall function arguments)))

(defmethod browser-adapter-open ((adapter function-browser-adapter) url)
  (%function-adapter-call (%adapter-functions adapter) :open (list :url url)))

(defmethod browser-adapter-navigate ((adapter function-browser-adapter) session-id url)
  (%function-adapter-call (%adapter-functions adapter) :navigate
                          (list :session-id session-id :url url)))

(defmethod browser-adapter-snapshot ((adapter function-browser-adapter) session-id)
  (%function-adapter-call (%adapter-functions adapter) :snapshot
                          (list :session-id session-id)))

(defmethod browser-adapter-click ((adapter function-browser-adapter) session-id selector)
  (%function-adapter-call (%adapter-functions adapter) :click
                          (list :session-id session-id :selector selector)))

(defmethod browser-adapter-type ((adapter function-browser-adapter) session-id selector text)
  (%function-adapter-call (%adapter-functions adapter) :type
                          (list :session-id session-id :selector selector :text text)))

(defmethod browser-adapter-screenshot ((adapter function-browser-adapter) session-id)
  (%function-adapter-call (%adapter-functions adapter) :screenshot
                          (list :session-id session-id)))

(defmethod browser-adapter-close ((adapter function-browser-adapter) session-id)
  (%function-adapter-call (%adapter-functions adapter) :close
                          (list :session-id session-id)))

(defun %validate-adapter-functions (functions allowed description)
  (unless (and (listp functions) (evenp (length functions)))
    (%config-invalid "~A functions must be a plist, got ~S." description functions))
  (loop for (key value) on functions by #'cddr
        do (unless (member key allowed :test #'eq)
             (%config-invalid "Unknown ~A action ~S." description key))
           (unless (functionp value)
             (%config-invalid "~A action ~S must be a function, got ~S."
                              description key value)))
  (copy-list functions))

(defun make-disabled-browser-adapter (&key (name :disabled)
                                           (reason "Browser adapter is disabled."))
  "Create a fail-closed disabled browser adapter."
  (unless (and name (symbolp name))
    (%config-invalid "Browser adapter name must be a symbol, got ~S." name))
  (unless (and (stringp reason) (plusp (length reason)))
    (%config-invalid "Browser adapter reason must be a non-empty string."))
  (make-instance 'disabled-browser-adapter :name name :reason reason))

(defun make-function-browser-adapter (&key (name :function) functions)
  "Create a browser adapter backed by a function plist of actions.

Supported action keys: :OPEN :NAVIGATE :SNAPSHOT :CLICK :TYPE :SCREENSHOT :CLOSE.
Each function receives a plist of arguments and returns a string or plist."
  (unless (and name (symbolp name))
    (%config-invalid "Browser adapter name must be a symbol, got ~S." name))
  (make-instance 'function-browser-adapter
                 :name name
                 :functions
                 (%validate-adapter-functions
                  (or functions '())
                  '(:open :navigate :snapshot :click :type :screenshot :close)
                  "Browser adapter")))

;;; Computer-use adapter protocol

(defclass computer-use-adapter ()
  ()
  (:documentation "Pluggable desktop computer-use adapter protocol; defaults to disabled/fail-closed."))

(defgeneric computer-use-adapter-name (adapter)
  (:documentation "Return the display name of computer-use ADAPTER."))
(defgeneric computer-use-adapter-available-p (adapter)
  (:documentation "Return true when ADAPTER can execute computer-use actions."))
(defgeneric computer-use-adapter-screenshot (adapter)
  (:documentation "Capture a screenshot through computer-use ADAPTER."))
(defgeneric computer-use-adapter-click (adapter x y button)
  (:documentation "Perform a click at X/Y with optional BUTTON through ADAPTER."))
(defgeneric computer-use-adapter-type (adapter text)
  (:documentation "Type TEXT through computer-use ADAPTER."))
(defgeneric computer-use-adapter-key (adapter key)
  (:documentation "Send KEY through computer-use ADAPTER."))

(defmethod computer-use-adapter-name ((adapter computer-use-adapter))
  (declare (ignore adapter))
  :disabled)

(defmethod computer-use-adapter-available-p ((adapter computer-use-adapter))
  (declare (ignore adapter))
  nil)

(defun %computer-unavailable (adapter)
  (error 'computer-use-adapter-unavailable
         :reason (format nil "Computer-use adapter ~S is not available; inject an adapter."
                         (computer-use-adapter-name adapter))))

(defmethod computer-use-adapter-screenshot ((adapter computer-use-adapter))
  (%computer-unavailable adapter))

(defmethod computer-use-adapter-click ((adapter computer-use-adapter) x y button)
  (declare (ignore x y button))
  (%computer-unavailable adapter))

(defmethod computer-use-adapter-type ((adapter computer-use-adapter) text)
  (declare (ignore text))
  (%computer-unavailable adapter))

(defmethod computer-use-adapter-key ((adapter computer-use-adapter) key)
  (declare (ignore key))
  (%computer-unavailable adapter))

(defclass disabled-computer-use-adapter (computer-use-adapter)
  ((name :initarg :name :initform :disabled :reader %adapter-name)
   (reason :initarg :reason :initform "Computer-use adapter is disabled."
           :reader %adapter-reason))
  (:documentation "Fail-closed computer-use adapter."))

(defmethod computer-use-adapter-name ((adapter disabled-computer-use-adapter))
  (%adapter-name adapter))

(defclass function-computer-use-adapter (computer-use-adapter)
  ((name :initarg :name :initform :function :reader %adapter-name)
   (functions :initarg :functions :initform '() :reader %adapter-functions))
  (:documentation "Computer-use adapter delegating actions to a function plist."))

(defmethod computer-use-adapter-name ((adapter function-computer-use-adapter))
  (%adapter-name adapter))

(defmethod computer-use-adapter-available-p ((adapter function-computer-use-adapter))
  (declare (ignore adapter))
  t)

(defun %computer-function-call (adapter action arguments)
  (let ((function (getf (%adapter-functions adapter) action)))
    (unless (functionp function)
      (error 'computer-use-adapter-error
             :reason (format nil "Computer-use adapter does not implement action ~S." action)))
    (funcall function arguments)))

(defmethod computer-use-adapter-screenshot ((adapter function-computer-use-adapter))
  (%computer-function-call adapter :screenshot '()))

(defmethod computer-use-adapter-click ((adapter function-computer-use-adapter) x y button)
  (%computer-function-call adapter :click
                           (list :x x :y y :button button)))

(defmethod computer-use-adapter-type ((adapter function-computer-use-adapter) text)
  (%computer-function-call adapter :type (list :text text)))

(defmethod computer-use-adapter-key ((adapter function-computer-use-adapter) key)
  (%computer-function-call adapter :key (list :key key)))

(defun make-disabled-computer-use-adapter (&key (name :disabled)
                                                (reason "Computer-use adapter is disabled."))
  "Create a fail-closed disabled computer-use adapter."
  (unless (and name (symbolp name))
    (%config-invalid "Computer-use adapter name must be a symbol, got ~S." name))
  (unless (and (stringp reason) (plusp (length reason)))
    (%config-invalid "Computer-use adapter reason must be a non-empty string."))
  (make-instance 'disabled-computer-use-adapter :name name :reason reason))

(defun make-function-computer-use-adapter (&key (name :function) functions)
  "Create a computer-use adapter backed by a function plist.

Supported action keys: :SCREENSHOT :CLICK :TYPE :KEY; each receives an args plist."
  (unless (and name (symbolp name))
    (%config-invalid "Computer-use adapter name must be a symbol, got ~S." name))
  (make-instance 'function-computer-use-adapter
                 :name name
                 :functions
                 (%validate-adapter-functions
                  (or functions '())
                  '(:screenshot :click :type :key)
                  "Computer-use adapter")))
