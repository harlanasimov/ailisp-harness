(asdf:defsystem "lisp-harness-security"
  :description "Explicit Security Manager, policy decisions, capabilities, obligations, and context injection."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness-platform")
  :pathname "src/security"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "model")
               (:file "capability")))
