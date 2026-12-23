(asdf:defsystem "ailh-builtins"
  :description "AILisp Harness first-party built-in tool catalog."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-foundation" "ailh-security" "ailh-content" "ailh-tools" "ailh-execution-adapters")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/builtins"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "util")
   (:file "web-config")
   (:file "filesystem")
   (:file "image")
   (:file "process")
   (:file "advanced")
   (:file "web")
   (:file "interaction")
   (:file "catalog")
  )
)
