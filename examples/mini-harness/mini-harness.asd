(asdf:defsystem "mini-harness"
  :description "Mini-harness built on ailh-boot with selected core plugin bundles."
  :version "0.1.0"
  :license "AGPL-3.0-only"
  :depends-on ("ailh-boot" "ailh-foundation" "ailh-kernel" "ailh-agent-runtime" "ailh-agent-protocol" "ailh-llm" "ailh-tools" "ailh-session" "ailh-workflow" "ailh-integrations")
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "harness")
               (:file "extensions")
               (:file "scenarios")
               (:file "governance")
               (:file "main")))
