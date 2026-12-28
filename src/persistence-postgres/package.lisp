(defpackage #:ailh-persistence-postgres
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:+ailisp-harness-version+
                #:make-config-spec
                #:plugin-config-spec
                #:plugin-config-value
                #:plugin-stop)
  (:import-from #:ailh-persistence
                #:invalid-persistence-config
                #:persistence-backend-provider-plugin
                #:persistence-backend-provider-build-service)
  (:import-from #:ailh-persistence-sql
                #:sql-backend
                #:sql-backend-connect
                #:sql-backend-disconnect
                #:sql-backend-execute
                #:sql-backend-query
                #:sql-backend-dialect
                #:sql-backend-description
                #:sql-backend-ensure-ready
                #:disconnect-sql-backend
                #:sql-persistence-error
                #:make-sql-persistence-service)
  (:documentation "PostgreSQL persistence provider plugin implementing the RFC-0015 persistence protocols over native libpq.")
  (:export
   #:postgres-backend
   #:make-postgres-backend
   #:postgres-backend-host
   #:postgres-backend-port
   #:postgres-backend-database-name
   #:postgres-backend-username
   #:postgres-backend-password-env
   #:postgres-backend-sslmode
   #:postgres-backend-connect-timeout
   #:postgres-connection-string
   #:persistence-postgres-backend-plugin
   #:make-persistence-postgres-backend-plugin
   #:postgres-library-candidates))
