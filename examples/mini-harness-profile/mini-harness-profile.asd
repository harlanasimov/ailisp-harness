(asdf:defsystem "mini-harness-profile"
  :description "Profile-driven mini-harness composing core bundles, an external hello plugin, disabled/replaced rows, service binding, and protected-service governance."
  :version "0.1.0"
  :license "AGPL-3.0-only"
  :depends-on ("ailh-boot" "ailh-kernel" "ailh-plugin-hello")
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "profile")
               (:file "protected")
               (:file "main")))
