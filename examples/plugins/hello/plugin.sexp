(:id :hello
 :system "ailh-plugin-hello"
 :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
 :description "Reference plugin providing a configurable greeting service, scoped contribution, and typed event response."
 :version "1.0.0"
 :kernel-compatibility (:min-version "0.3.1")
 :manifest-version 2
 :dependencies (:required nil :optional nil)
 :lifecycle (:resolve "AILH-KERNEL:PLUGIN-RESOLVE"
             :initialize "AILH-KERNEL:PLUGIN-INITIALIZE"
             :activate "AILH-KERNEL:PLUGIN-ACTIVATE"
             :deactivate "AILH-KERNEL:PLUGIN-DEACTIVATE"
             :stop "AILH-KERNEL:PLUGIN-STOP"
             :unload "AILH-KERNEL:PLUGIN-UNLOAD"
             :health "AILH-KERNEL:PLUGIN-HEALTH")
 :provides (:services ((:id :hello/greeting :version "1.0"))
            :events ((:type :hello/greet)))
 :consumes (:services nil :events ((:type :hello/greet)))
 :configuration (:optional (:greeting :recipient :punctuation))
 :capabilities (:greeting-service :typed-events)
 :permissions nil)
