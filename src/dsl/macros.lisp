(in-package #:ailh-dsl)

;;; Declarative RFC-0014 definition macros

(defun %emit-definition-expansion (macro-name name clauses)
  (let* ((form (list* macro-name name clauses))
         (spec (%normalize-definition-form macro-name name clauses))
         (source-file (%current-source-file)))
    `(make-definition
      :kind ,(getf spec :kind)
      :id ',name
      :name ,(getf spec :name)
      :version ,(getf spec :version)
      :description ,(getf spec :description)
      :schema :ailh-definition
      :owner :dsl
      :source ',(list :file source-file :form form)
      :metadata ',(getf spec :metadata)
      :content ',(copy-tree spec)
      :dependencies ',(getf spec :dependencies)
      :status :validated)))

(defmacro define-definition (kind name &body clauses)
  "Expand a generic definition form to the macro matching KIND and NAME.

KIND is a definition kind keyword such as :AGENT or :TOOL. Like the specific
macros, expansion validates declaratively and produces an immutable definition
without runtime side effects."
  (let ((macro-name
          (case kind
            ((:agent agent) 'define-agent)
            ((:tool tool) 'define-tool)
            ((:workflow workflow) 'define-workflow)
            ((:policy policy) 'define-policy)
            ((:plugin plugin) 'define-plugin)
            ((:memory-scope memory-scope) 'define-memory-scope)
            ((:memory-policy memory-policy) 'define-memory-policy)
            ((:memory-processor memory-processor) 'define-memory-processor)
            ((:memory-retrieval memory-retrieval) 'define-memory-retrieval)
            ((:memory-consolidation memory-consolidation) 'define-memory-consolidation)
            ((:execution-profile execution-profile) 'define-execution-profile)
            ((:model model) 'define-model)
            ((:team team) 'define-team)
            ((:runtime runtime runtime-profile) 'define-runtime-profile)
            (otherwise
             (error 'dsl-syntax-error
                    :form (list 'define-definition kind name)
                    :reason (format nil "Unknown definition kind ~S." kind))))))
    (%emit-definition-expansion macro-name name clauses)))

(defmacro define-agent (name &body clauses)
  "Declaratively define an immutable RFC-0014 AGENT-DEFINITION."
  (%emit-definition-expansion 'define-agent name clauses))

(defmacro define-tool (name &body clauses)
  "Declaratively define an immutable RFC-0014 TOOL-DEFINITION."
  (%emit-definition-expansion 'define-tool name clauses))

(defmacro define-workflow (name &body clauses)
  "Declaratively define an immutable RFC-0014 WORKFLOW-DEFINITION."
  (%emit-definition-expansion 'define-workflow name clauses))

(defmacro define-policy (name &body clauses)
  "Declaratively define an immutable RFC-0014 POLICY-DEFINITION."
  (%emit-definition-expansion 'define-policy name clauses))

(defmacro define-plugin (name &body clauses)
  "Declaratively define an immutable RFC-0014 PLUGIN-DEFINITION."
  (%emit-definition-expansion 'define-plugin name clauses))

(defmacro define-memory-scope (name &body clauses)
  "Declaratively define an immutable RFC-0014 MEMORY-DEFINITION (:MEMORY-SCOPE)."
  (%emit-definition-expansion 'define-memory-scope name clauses))

(defmacro define-memory-policy (name &body clauses)
  "Declaratively define an immutable RFC-0014 MEMORY-DEFINITION (:MEMORY-POLICY)."
  (%emit-definition-expansion 'define-memory-policy name clauses))

(defmacro define-memory-processor (name &body clauses)
  "Declaratively define an immutable RFC-0014 MEMORY-DEFINITION (:MEMORY-PROCESSOR)."
  (%emit-definition-expansion 'define-memory-processor name clauses))

(defmacro define-memory-retrieval (name &body clauses)
  "Declaratively define an immutable RFC-0014 MEMORY-DEFINITION (:MEMORY-RETRIEVAL)."
  (%emit-definition-expansion 'define-memory-retrieval name clauses))

(defmacro define-memory-consolidation (name &body clauses)
  "Declaratively define an immutable RFC-0014 MEMORY-DEFINITION (:MEMORY-CONSOLIDATION)."
  (%emit-definition-expansion 'define-memory-consolidation name clauses))

(defmacro define-execution-profile (name &body clauses)
  "Declaratively define an immutable RFC-0014 EXECUTION-PROFILE-DEFINITION."
  (%emit-definition-expansion 'define-execution-profile name clauses))

(defmacro define-model (name &body clauses)
  "Declaratively define an immutable RFC-0014 MODEL-DEFINITION."
  (%emit-definition-expansion 'define-model name clauses))

(defmacro define-team (name &body clauses)
  "Declaratively define an immutable RFC-0014 TEAM-DEFINITION."
  (%emit-definition-expansion 'define-team name clauses))

(defmacro define-runtime-profile (name &body clauses)
  "Declaratively define an immutable RFC-0014 RUNTIME-DEFINITION profile composition."
  (%emit-definition-expansion 'define-runtime-profile name clauses))
