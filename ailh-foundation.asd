(asdf:defsystem "ailh-foundation"
  :description "AILisp Harness shared foundation and infrastructure."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/foundation"
  :serial t
  :components (
   (:module "config"
    :pathname "config"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "schema") (:file "schema-normalizers") (:file "schema-validation") (:file "layers") (:file "domains")))
   (:module "event-registry"
    :pathname "event-registry"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "envelope") (:file "schema") (:file "registry") (:file "contracts")))
   (:module "json"
    :pathname "json"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "codec") (:file "conversion")))
   (:module "definition-registry"
    :pathname "definition-registry"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "descriptor") (:file "registry")))
   (:module "ir"
    :pathname "ir"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "tool-schema")))
   (:module "transport"
    :pathname "transport"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "socket-adapter") (:file "native-socket") (:file "fake-socket") (:file "json-rpc") (:file "process") (:file "http")))
   (:module "telemetry"
    :pathname "telemetry"
    :serial t
    :components ((:file "package") (:file "conditions") (:file "context") (:file "records") (:file "collector")))
  )
)
