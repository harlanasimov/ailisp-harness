(asdf:defsystem "ailh-content"
  :description "AILisp Harness shared content, artifact, and attachment contracts."
  :version (:read-file-line "VERSION")
  :license "AGPL-3.0-only"
  :depends-on ("ailh-foundation" "ailh-kernel" "ailh-llm" "ailh-persistence" "ailh-platform")
  :in-order-to ((test-op (test-op "ailh-tests")))
  :pathname "src/content"
  :serial t
  :components (
   (:file "package")
   (:file "conditions")
   (:file "contracts")
   (:file "base64")
   (:file "media")
   (:file "content-store")
   (:file "artifact-service")
   (:file "attachment-store")
   (:file "plugin")
   (:file "persistence-codecs")))
