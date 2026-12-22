(asdf:defsystem "ailh-security"
  :description "Explicit Security Manager, policy decisions, capabilities, obligations, and context injection."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh" "ailh-platform")
  :pathname "src/security"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "model")
               (:file "capability")))
