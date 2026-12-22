(asdf:defsystem "lisp-harness-event-registry"
  :description "Declarative event type descriptors, versioning/upcasting, and consumer handler registry."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "src/event-registry"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "registry")))
