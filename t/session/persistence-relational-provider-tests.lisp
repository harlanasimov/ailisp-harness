(in-package #:ailh-tests)

(in-suite :ailh-persistence-relational)

(defun prp-register-event-codecs (registry)
  (dolist (type '(:created :updated :started))
    (ailh-persistence:register-persistence-event-codec
     registry :type type :version 1 :encoder #'identity :decoder #'identity)))

(defun prp-applied-migrations (backend)
  (ailh-persistence-sql:call-with-sql-transaction
   backend
   (lambda ()
     (ailh-persistence-sql:sql-backend-query
      backend
      "SELECT version, checksum FROM ailh_schema_migrations ORDER BY version"
      nil))))

(defun prp-check-sql-schema-migration (backend)
  (ailh-persistence-sql:sql-backend-ensure-ready backend)
  (let ((rows (prp-applied-migrations backend)))
    (is (= 1 (length rows)))
    (is (string= "001-initial-schema" (first (first rows))))
    (is (plusp (length (second (first rows))))))
  (ailh-persistence-sql:disconnect-sql-backend backend)
  (ailh-persistence-sql:sql-backend-ensure-ready backend)
  (let ((rows (prp-applied-migrations backend)))
    (is (= 1 (length rows)))
    (is (string= "001-initial-schema" (first (first rows))))))

(defun prp-check-provider-conformance (backend collection)
  (declare (ignore collection))
  (let ((registry (ailh-persistence:make-persistence-codec-registry)))
    (with-persistence-codec-registry (registry)
      (prp-register-event-codecs registry)
      (prp-check-sql-schema-migration backend)
      (let ((service (ailh-persistence-sql:make-sql-persistence-service backend)))
        (pconf-check-state-repository-contract
         (ailh-persistence-sql:make-sql-state-repository
          backend :collection "pconf-state"))
        (pconf-check-event-store-contract
         (ailh-persistence:persistence-service-event-store service))
        (pconf-check-checkpoint-store-contract
         (ailh-persistence:persistence-service-checkpoint-store service))
        (pconf-check-checkpoint-storage-contract
         (ailh-persistence:persistence-service-checkpoint-store service))
        (pconf-check-definition-snapshot-store-contract
         (ailh-persistence:persistence-service-definition-store service))
        (pconf-check-outbox-store-contract
         (ailh-persistence:persistence-service-outbox service))
        (pconf-check-inbox-store-contract
         (ailh-persistence:persistence-service-inbox service))
        (pconf-check-idempotency-store-contract
         (ailh-persistence:persistence-service-idempotency-store service))
        (pconf-check-reconciliation-service-contract
         (ailh-persistence:persistence-service-reconciliation-service service))
        (pconf-check-runtime-lease-store-contract
         (ailh-persistence-sql:make-sql-runtime-lease-store backend))))))

(defun prp-check-sql-transaction-and-value-roundtrip (backend collection)
  (let* ((repository (ailh-persistence-sql:make-sql-state-repository
                      backend :collection collection))
         (rollback-id "pconf-tx-rollback")
         (unicode-id (format nil "pconf-unicode-é-'\"-\\-id"))
         (payload (list :title "héllo 世界 'quote' \\slash" :status :running)))
    (handler-case
        (call-with-transaction
         repository
         (lambda ()
           (repository-save
            repository
            (make-persistent-record :id rollback-id :kind :task
                                    :payload (list :status :pending)))
           (error "forced rollback")))
      (error () nil))
    (is (null (repository-get repository rollback-id))
        "SQL transaction rollback must not persist the failed write.")
    (repository-save
     repository
     (make-persistent-record :id unicode-id :kind :task :payload payload))
    (let ((loaded (repository-get repository unicode-id)))
      (is (not (null loaded)))
      (is (equal payload (persistent-record-payload loaded)))
      (is (equal unicode-id (entity-id loaded))))))

(test persistence-sqlite-provider-conformance
  (m24-with-temp-dir (directory)
    (let* ((database-path
             (namestring (merge-pathnames "persistence.sqlite" directory)))
           (plugin
             (ailh-persistence-sqlite:make-persistence-sqlite-backend-plugin
              :database-path database-path)))
      (is (eq :provider/persistence-sqlite (ailh-kernel:plugin-id plugin)))
      (signals invalid-plugin-config-value
        (ailh-persistence-sqlite:make-persistence-sqlite-backend-plugin
         :database-path 42))
      (signals ailh-persistence:invalid-persistence-config
        (ailh-persistence-sqlite:make-sqlite-backend
         :database-path "relative.sqlite"))
      (signals ailh-persistence:invalid-persistence-config
        (ailh-persistence-sqlite:make-sqlite-backend
         :database-path database-path :busy-timeout-ms -1))
      (let* ((catalog (ailh-boot:default-core-plugin-catalog))
             (descriptor
               (ailh-boot:core-plugin-catalog-find-descriptor
                catalog :provider/persistence-sqlite)))
        (is (not (null descriptor)))
        (is (string= "ailh-persistence-sqlite"
                     (ailh-kernel:plugin-descriptor-system descriptor)))
        (is (member :session-persistence
                    (ailh-kernel:plugin-descriptor-permissions descriptor)
                    :test #'eq)))
      (let ((service
              (ailh-persistence:persistence-backend-provider-build-service
               plugin nil)))
        (is (typep service 'ailh-persistence:persistence-service))
        (is (typep (ailh-persistence:persistence-service-event-store service)
                   'ailh-persistence-sql:sql-event-store))
        (ailh-kernel:plugin-stop plugin nil))
      (let ((backend
              (ailh-persistence-sqlite:make-sqlite-backend
               :database-path database-path :busy-timeout-ms 5000)))
        (unwind-protect
             (progn
               (ailh-persistence-sql:sql-backend-ensure-ready backend)
               (is (eq :sqlite (ailh-persistence-sql:sql-backend-dialect backend)))
               (is (search database-path
                           (getf (ailh-persistence-sql:sql-backend-description backend)
                                 :database-path)))
               (prp-check-provider-conformance backend "pconf-sqlite")
               (prp-check-sql-transaction-and-value-roundtrip
                backend "pconf-sqlite-roundtrip"))
          (ailh-persistence-sql:disconnect-sql-backend backend))))))

(test persistence-postgres-provider-config-and-plugin-metadata
  (let ((plugin
          (ailh-persistence-postgres:make-persistence-postgres-backend-plugin
           :host "db.example.test" :port 5433
           :database-name "ailh" :username "ailh")))
    (is (eq :provider/persistence-postgres (ailh-kernel:plugin-id plugin)))
    (signals invalid-plugin-config-value
      (ailh-persistence-postgres:make-persistence-postgres-backend-plugin
       :port "5432"))
    (signals invalid-plugin-config-value
      (ailh-persistence-postgres:make-persistence-postgres-backend-plugin
       :database-name 42)))
  (signals ailh-persistence:invalid-persistence-config
    (ailh-persistence-postgres:make-postgres-backend :database-name nil))
  (signals ailh-persistence:invalid-persistence-config
    (ailh-persistence-postgres:make-postgres-backend
     :database-name "ailh" :port 0))
  (signals ailh-persistence:invalid-persistence-config
    (ailh-persistence-postgres:make-postgres-backend
     :database-name "ailh" :connect-timeout 0))
  (let* ((backend
           (ailh-persistence-postgres:make-postgres-backend
            :host "db.example.test" :port 5433 :database-name "ailh"
            :username "user" :sslmode "require" :connect-timeout 7))
         (connection-string
           (ailh-persistence-postgres:postgres-connection-string backend))
         (description
           (ailh-persistence-sql:sql-backend-description backend)))
    (is (search "host='db.example.test'" connection-string))
    (is (search "port='5433'" connection-string))
    (is (search "dbname='ailh'" connection-string))
    (is (search "user='user'" connection-string))
    (is (search "sslmode='require'" connection-string))
    (is (search "connect_timeout='7'" connection-string))
    (is (not (search "password=" connection-string)))
    (is (eq :postgres (getf description :dialect)))
    (is (equal "db.example.test" (getf description :host)))
    (is (= 5433 (getf description :port))))
  (let ((quoted
          (ailh-persistence-postgres:postgres-connection-string
           (ailh-persistence-postgres:make-postgres-backend
            :host "host name" :database-name "db'name"
            :password-env "AILH_TEST_PGPASSWORD_FOR_QUOTING"))))
    (is (search "host='host name'" quoted))
    (is (search "dbname='db\\'name'" quoted)))
  (let ((backend
          (ailh-persistence-postgres:make-postgres-backend
           :database-name "ailh"
           :password-env "AILH_TEST_MISSING_PG_PASSWORD_ENV")))
    (signals ailh-persistence:invalid-persistence-config
      (ailh-persistence-sql:sql-backend-connect backend)))
  (let* ((catalog (ailh-boot:default-core-plugin-catalog))
         (descriptor
           (ailh-boot:core-plugin-catalog-find-descriptor
            catalog :provider/persistence-postgres)))
    (is (not (null descriptor)))
    (is (string= "ailh-persistence-postgres"
                 (ailh-kernel:plugin-descriptor-system descriptor)))
    (is (member :session-persistence
                (ailh-kernel:plugin-descriptor-permissions descriptor)
                :test #'eq))))

(test persistence-postgres-provider-conformance
  (let ((port (uiop:getenv "AILH_TEST_POSTGRES_PORT")))
    (if (null port)
        (skip "PostgreSQL provider conformance disabled (set AILH_TEST_POSTGRES_PORT to a dedicated fresh database; optional AILH_TEST_POSTGRES_HOST, AILH_TEST_POSTGRES_DATABASE, AILH_TEST_POSTGRES_USERNAME, AILH_TEST_POSTGRES_PASSWORD_ENV).")
        (let* ((username (uiop:getenv "AILH_TEST_POSTGRES_USERNAME"))
               (password-env (uiop:getenv "AILH_TEST_POSTGRES_PASSWORD_ENV"))
               (backend
                 (ailh-persistence-postgres:make-postgres-backend
                  :host (or (uiop:getenv "AILH_TEST_POSTGRES_HOST") "127.0.0.1")
                  :port (parse-integer port)
                  :database-name (or (uiop:getenv "AILH_TEST_POSTGRES_DATABASE")
                                     "postgres")
                  :username (if (and username (plusp (length username))) username "postgres")
                  :password-env (and password-env
                                     (plusp (length password-env))
                                     password-env)
                  :connect-timeout 5)))
          (unwind-protect
               (progn
                 (ailh-persistence-sql:sql-backend-ensure-ready backend)
                 (is (eq :postgres
                         (ailh-persistence-sql:sql-backend-dialect backend)))
                 (prp-check-provider-conformance backend "pconf-postgres")
                 (prp-check-sql-transaction-and-value-roundtrip
                  backend "pconf-postgres-roundtrip"))
            (ailh-persistence-sql:disconnect-sql-backend backend))))))
