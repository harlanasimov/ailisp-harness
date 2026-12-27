(asdf:defsystem "mini-harness"
  :description "Mini-harness built on ailh-boot with selected core plugin bundles."
  :version "0.1.0"
  :license "AGPL-3.0-only"
  :depends-on ("ailh-boot" "ailh-foundation" "ailh-kernel" "ailh-agent" "ailh-llm" "ailh-tools")
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "harness")
               (:file "extensions")
               (:file "main")))
