(asdf:defsystem "ailh-builtins"
  :description "AILisp Harness first-party built-in tool catalog."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-content" "ailh-execution-core" "ailh-foundation" "ailh-kernel" "ailh-platform" "ailh-tools")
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
   (:file "web-extract")
   (:file "web-pdf")
   (:file "web")
   (:file "web-search")
   (:file "web-binary")
   (:file "interaction")
   (:file "catalog")
   (:file "plugin")
  )
)
