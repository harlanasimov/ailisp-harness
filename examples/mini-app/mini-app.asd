(asdf:defsystem "mini-app"
  :description "Minimal standalone application built directly on ailh-kernel."
  :version "0.1.0"
  :license "AGPL-3.0-only"
  :depends-on ("ailh-kernel")
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "plugin")
               (:file "main")))
