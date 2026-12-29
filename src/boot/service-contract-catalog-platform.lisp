(in-package #:ailh-boot)

(defparameter +service-contract-inventory-part-3+
  '
((:id :context-controller :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-agent-protocol" :interface-system
  "ailh-agent-protocol" :implementation-systems ("ailh-context-bridge") :provider-plugin
  :core/context :required-services
  (:context-budgets :context-compaction :context-spill :content-store) :optional-services
  nil :consumer-systems ("ailh-agent-runtime" "ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Active context controller core plugin service in ailh-context-bridge over the governor protocol; requires context budget/policy and content services; runtime resolves the service contract and calls context-controller-for-run for each agent/model.")
 (:id :session-persistence :contract-version "1.0" :status :active :kind :core-service
  :category :session-persistence :owner-system "ailh-session" :interface-system
  "ailh-session" :implementation-systems nil :provider-plugin :core/session
  :required-services (:session-backend-provider) :optional-services
  (:persistence-service) :consumer-systems
  ("ailh-application" "ailh-control" "ailh-observability" "ailh-orchestration"
   "ailh-orchestration-runtime" "ailh-services" "ailh-skills" "ailh-workflow")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:session-persistence) :notes
  "Protected durable session persistence/projection/replay/export service contract.")
 (:id :session-backend :contract-version "1.0" :status :active :kind :core-service
  :category :session-persistence :owner-system "ailh-session" :interface-system
  "ailh-session" :implementation-systems nil :provider-plugin :core/session
  :required-services (:session-backend-provider) :optional-services nil :consumer-systems
  ("ailh-application" "ailh-control" "ailh-orchestration" "ailh-orchestration-runtime"
   "ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:session-persistence) :notes
  "Protected session backend/handle protocol contract.")
 (:id :session-backend-provider :contract-version "1.0" :status :active :kind
  :core-service :category :session-persistence :owner-system "ailh-session"
  :interface-system "ailh-session" :implementation-systems nil :provider-plugin
  :provider/session-memory :provider-plugins
  (:provider/session-memory :provider/session-file) :required-services nil
  :optional-services nil :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:session-persistence) :notes
  "Protected replaceable session storage provider contract; exactly one active provider plugin supplies the durable backend to :core/session.")
 (:id :persistence-service :contract-version "1.0" :status :active :kind :core-service
  :category :session-persistence :owner-system "ailh-persistence" :interface-system
  "ailh-persistence" :implementation-systems nil :provider-plugin :core/persistence
  :required-services (:persistence-backend-provider) :optional-services nil
  :consumer-systems
  ("ailh-agent-runtime" "ailh-orchestration" "ailh-session"
   "ailh-workflow")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:session-persistence) :notes
  "Protected persistence service contract; concrete backends must pass persistence conformance tests.")
 (:id :persistence-backend-provider :contract-version "1.0" :status :active :kind
  :core-service :category :session-persistence :owner-system "ailh-persistence"
  :interface-system "ailh-persistence" :implementation-systems nil :provider-plugin
  :provider/persistence-memory :provider-plugins
  (:provider/persistence-memory :provider/persistence-file
   :provider/persistence-postgres :provider/persistence-sqlite) :required-services nil
  :optional-services nil :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:session-persistence) :notes
  "Protected replaceable persistence storage provider contract; exactly one active provider plugin supplies the concrete stores to :core/persistence.")
 (:id :observability-hooks :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-observability" :interface-system "ailh-observability"
  :implementation-systems nil :provider-plugin :core/observability :required-services nil
  :optional-services (:session-persistence) :consumer-systems ("ailh-application")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Observability provenance/cost hooks and OTLP exporter service served by the built-in :core/observability plugin.")
 (:id :skill-registry :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-skills" :interface-system "ailh-skills"
  :implementation-systems nil :provider-plugin :core/skills :required-services nil
  :optional-services nil :consumer-systems
  ("ailh-orchestration-runtime" "ailh-services" "ailh-workflow") :composition-systems nil
  :events (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Skill registry/loader contract served by the built-in :core/skills plugin; consumers resolve :skill-registry through the service registry.")
 (:id :skill-catalog :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-skills" :interface-system "ailh-skills"
  :implementation-systems nil :provider-plugin :core/skills :required-services nil
  :optional-services nil :consumer-systems ("ailh-orchestration-runtime")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Layered skill catalog served by the built-in :core/skills plugin.")
 (:id :workflow-registry :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-workflow" :interface-system "ailh-workflow"
  :implementation-systems nil :provider-plugin :core/workflow :required-services nil
  :optional-services nil :consumer-systems ("ailh-orchestration-runtime" "ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Workflow registry and durable workflow engine definition service served by the built-in :core/workflow plugin.")
 (:id :workflow-service :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-workflow" :interface-system "ailh-workflow"
  :implementation-systems nil :provider-plugin :core/workflow :required-services nil
  :optional-services (:task-service :security-manager :security-pipeline :skill-registry)
  :consumer-systems ("ailh-orchestration-runtime" "ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :workflow/created :workflow/ready :workflow/started :workflow/waiting
   :workflow/paused :workflow/resumed :workflow/step-scheduled
   :workflow/step-started :workflow/step-completed :workflow/step-failed
   :workflow/step-retry-wait :workflow/step-indeterminate :workflow/completed
   :workflow/failed :workflow/cancelled :workflow/compensating
   :workflow/compensated :workflow/manual-intervention-required
   :workflow/timer-fired :workflow/signal-received :workflow/approval-requested
   :workflow/approval-decided :workflow/plan-revised :workflow/compensation-started
   :workflow/compensation-completed :workflow/recovery-started
   :workflow/recovery-completed :workflow/checkpoint-created
   :workflow/activity-dispatched)
  :protected nil :permissions nil :notes
  "Durable workflow orchestration service served by the built-in :core/workflow plugin; owns planning, state machines, activity Effect dispatch, approvals, timers, signals, checkpoints, recovery, and task adaptation.")
 (:id :orchestration-scheduler :contract-version "1.0" :status :active :kind
  :core-service :category nil :owner-system "ailh-orchestration" :interface-system
  "ailh-orchestration" :implementation-systems nil :provider-plugin
  :core/orchestration-scheduler :required-services nil :optional-services nil
  :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Deterministic task-graph scheduler service served by the built-in :core/orchestration-scheduler plugin.")
 (:id :subagent-manager :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-orchestration" :interface-system "ailh-orchestration"
  :implementation-systems nil :provider-plugin :core/subagent-manager :required-services
  (:agent-loop) :optional-services (:session-persistence) :consumer-systems
  ("ailh-orchestration-runtime" "ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Managed subagent runtime and coordination provider service served by the built-in :core/subagent-manager plugin; resolves :agent-loop for subagent execution and optionally uses the session-service backend.")
 (:id :orchestration-runtime :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-orchestration-runtime-protocol" :interface-system
  "ailh-orchestration-runtime-protocol" :implementation-systems
  ("ailh-orchestration-runtime") :provider-plugin :core/orchestration :required-services
  (:tool-registry :tool-executor :skill-registry :skill-catalog :workflow-registry
   :subagent-manager)
  :optional-services (:session-persistence) :consumer-systems
  ("ailh-application" "ailh-control" "ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Orchestration product runtime (workflows, jobs, subagents, product tools) served by the built-in :core/orchestration plugin in the core ailh-orchestration-runtime package; consumers depend on ailh-orchestration-runtime-protocol and resolve :orchestration-runtime through the service contract, using the authoritative service registry.")
 (:id :host/control-plane :contract-version "1.0" :status :active :kind :host-service
  :category nil :owner-system "ailh-services" :interface-system "ailh-control"
  :implementation-systems nil :provider-plugin nil :required-services nil
  :optional-services nil :consumer-systems ("ailh-services") :composition-systems nil
  :events (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Host-provided control plane for serve/control/socket/ACP/SDK modes.")
 (:id :host/session-backend :contract-version "1.0" :status :active :kind :host-service
  :category nil :owner-system "ailh-services" :interface-system "ailh-session"
  :implementation-systems nil :provider-plugin nil :required-services nil
  :optional-services nil :consumer-systems nil :composition-systems ("ailh-services")
  :events (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Host-provided file or memory session backend resolved for every host mode.")
 (:id :host/runtime :contract-version "1.0" :status :active :kind :host-service :category
  nil :owner-system "ailh-services" :interface-system "ailh-services"
  :implementation-systems nil :provider-plugin nil :required-services nil
  :optional-services nil :consumer-systems ("ailh-services") :composition-systems nil
  :events (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Host-provided runtime composed for profile and mode launches.")
 (:id :host/control-host-factory :contract-version "1.0" :status :active :kind
  :host-service :category nil :owner-system "ailh-services" :interface-system
  "ailh-control" :implementation-systems nil :provider-plugin nil :required-services
  (:host/control-plane :host/session-backend :host/runtime) :optional-services nil
  :consumer-systems ("ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Deferred control-host factory service used by protocol modes.")
 (:id :hello/greeting :contract-version "1.0" :status :active :kind :reference-service
  :category nil :owner-system "ailh-plugin-hello" :interface-system "ailh-plugin-hello"
  :implementation-systems nil :provider-plugin :hello :required-services nil
  :optional-services nil :consumer-systems nil :composition-systems nil :events
  (:hello/greet :kernel/service-available :kernel/service-unavailable
   :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Reference external plugin service contract; used by the hello example and tests.")))
