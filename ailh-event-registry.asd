(asdf:defsystem "ailh-event-registry"
  :description "Declarative event type descriptors, versioning/upcasting, and consumer handler registry."
  :version "0.2.0"
  :depends-on ("ailh")
  :pathname "src/event-registry"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "registry")))
