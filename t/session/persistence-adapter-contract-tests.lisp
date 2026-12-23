(in-package #:ailh-tests)

(in-suite :ailh-session-m9)

(defun pac-sorted-ids (adapter)
  (sort (copy-list (persistence-session-adapter-ids adapter)) #'string<))

(defun pac-check-event-backend-contract (backend)
  (is (persistence-session-adapter-p backend))
  (is (eq :event-backend (persistence-session-adapter-kind backend)))
  (is (persistence-session-backend-p backend))
  (is (null (persistence-session-adapter-ids backend)))
  (is (not (persistence-session-adapter-exists-p backend "contract-session")))
  (let ((handle (open-session-handle backend "contract-session"
                                     :mode :write
                                     :metadata (list :contract t)
                                     :recover nil)))
    (unwind-protect
         (progn
           (session-handle-append-events
            handle
            (list (make-turn-start-event :turn 1)
                  (make-turn-end-event :turn 1 :stop-reason :completed)))
           (session-handle-flush handle))
      (session-handle-close handle)))
  (is (persistence-session-adapter-exists-p backend "contract-session"))
  (is (equal '("contract-session")
             (persistence-session-backend-ids backend)))
  (let ((events (persistence-session-read-events backend "contract-session")))
    (is (= 2 (length events)))
    (is (typep (first events) 'turn-start-event))
    (is (typep (second events) 'turn-end-event)))
  (let ((extension (persistence-session-append-extension-event
                    backend "contract-session"
                    :contract-extension (list :key :value) "contract")))
    (is (typep extension 'extension-event))
    (is (eq :contract-extension (extension-event-kind extension)))
    (is (equal '(:key :value) (extension-event-data extension)))
    (is (string= "contract" (extension-event-source extension))))
  (let* ((events (persistence-session-read-events backend "contract-session"))
         (event (third events)))
    (is (= 3 (length events)))
    (is (typep event 'extension-event))
    (let ((record (persistence-session-event-record event)))
      (is (eq :extension (getf record :type)))
      (is (eq :contract-extension (getf record :extension-kind)))
      (is (string= "contract" (getf record :extension-source)))
      (is (equal '(:key :value) (getf record :extension-data)))))
  (is (member (persistence-session-recover-backend backend "contract-session")
              '(t nil)))
  (is (persistence-session-adapter-delete backend "contract-session"))
  (is (not (persistence-session-adapter-exists-p backend "contract-session")))
  (is (not (persistence-session-adapter-delete backend "contract-session")))
  (is (null (persistence-session-adapter-ids backend))))

(test persistence-session-adapter-contract-memory-and-file
  (pac-check-event-backend-contract (make-memory-session-backend))
  (session-with-temp-dir (directory)
    (pac-check-event-backend-contract
     (make-file-session-backend :directory directory))))
