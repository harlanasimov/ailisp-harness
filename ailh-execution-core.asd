(asdf:defsystem "ailh-execution-core"
  :description "Execution core: unified backend protocol, profiles, request/result model, execution service, usage ledger, isolation/quota planning, container/remote boundaries, and fail-closed authorization enforcement."
  :version "0.2.0"
  :depends-on ("ailh" "ailh-platform" "ailh-security")
  :pathname "src/execution-core"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "profile")
               (:file "model")
               (:file "ledger")
               (:file "backend")
               (:file "isolation")
               (:file "container")
               (:file "remote")
               (:file "service")))
