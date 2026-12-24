(:id :hello
 :system "ailh-plugin-hello"
 :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
 :description "Reference plugin providing a configurable greeting service, scoped contribution, and typed event response."
 :version "1.0.0"
 :runtime-min-version "0.3.1"
 :manifest-version 1
 :service-contracts ((:id :hello/greeting :version "1.0")))
