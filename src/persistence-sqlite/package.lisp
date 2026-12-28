(defpackage #:ailh-persistence-sqlite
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
  (:documentation "SQLite persistence provider plugin implementing the RFC-0015 persistence protocols over native libsqlite3.")
  (:export
   #:sqlite-backend
   #:make-sqlite-backend
   #:sqlite-backend-database-path
   #:persistence-sqlite-backend-plugin
   #:make-persistence-sqlite-backend-plugin
   #:sqlite-library-candidates))
