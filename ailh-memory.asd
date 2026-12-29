(asdf:defsystem "ailh-memory"
  :description "AILisp Harness RFC-0013 memory and knowledge subsystem: models, scopes, provenance, guarded writes, hybrid retrieval, token-bounded context projection, knowledge graph, consolidation, and replaceable backends."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-content" "ailh-foundation" "ailh-kernel" "ailh-persistence" "ailh-platform" "ailh-security")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/memory"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "support")
   (:file "model")
   (:file "model-codecs")
   (:file "store")
   (:file "durable-store")
   (:file "vector")
   (:file "security")
   (:file "service")
   (:file "validation")
   (:file "retrieval")
   (:file "graph")
   (:file "consolidation")
   (:file "dsl")
   (:file "provider")
   (:file "registration")
   (:file "persistence-codecs")
   (:file "plugin")
  )
)
