(asdf:defsystem "ailh-event-registry"
  :description "Declarative event type descriptors, versioning/upcasting, and consumer handler registry."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh")
  :pathname "src/event-registry"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "registry")))
