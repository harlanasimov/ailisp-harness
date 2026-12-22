(asdf:defsystem "ailh.foundation"
  :description "AILisp Harness shared foundation and infrastructure."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.kernel")
  :pathname "src"
  :serial t
  :components (
   (:module "config"
    :pathname "config"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "schema")
               (:file "domains")))
   (:module "event-registry"
    :pathname "event-registry"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "registry")))
   (:module "json"
    :pathname "json"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "codec")
               (:file "conversion")))
   (:module "ir"
    :pathname "ir"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "tool-schema")))
   (:module "transport"
    :pathname "transport"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "json-rpc")
               (:file "process")
               (:file "http")))
   (:module "telemetry"
    :pathname "telemetry"
    :serial t
    :components ((:file "package")
               (:file "conditions")
               (:file "context")
               (:file "records")
               (:file "collector"))))
)
