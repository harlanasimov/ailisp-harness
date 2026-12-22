(asdf:defsystem "ailh-platform"
  :description "Injectable platform runtime primitives: clocks, deadlines, sleepers, locks, atomics, cancellation tokens, workers/schedulers, and bounded OS operations."
  :version "0.2.0"
  :pathname "src/platform"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "protocol")
               (:file "clock")
               (:file "native")
               (:file "fake")
               (:file "scheduler")
               (:file "cancellation")
               (:file "platform")))
