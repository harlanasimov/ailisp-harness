(asdf:defsystem "ailh-platform"
  :description "AILisp Harness portable platform runtime, threading, clocks, cancellation, and scheduler protocols."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/kernel/platform"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "runtime-adapter")
   (:file "xdg")
   (:file "native-runtime")
   (:file "fake-runtime")
   (:file "protocol")
   (:file "clock")
   (:file "native")
   (:file "fake")
   (:file "scheduler")
   (:file "cancellation")
   (:file "fiber")
   (:file "platform")
  )
)
