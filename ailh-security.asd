(asdf:defsystem "ailh-security"
  :description "Explicit Security Manager, policy decisions, capabilities, obligations, and context injection."
  :version "0.2.0"
  :depends-on ("ailh" "ailh-platform")
  :pathname "src/security"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "model")
               (:file "capability")))
