(in-package #:ailh-tests)

(in-suite :ailh-content)

(defun ct-octets (&rest values)
  (make-array (length values) :element-type '(unsigned-byte 8)
                              :initial-contents values))

(defun ct-utf8-bytes (text)
  (let* ((vector (sb-ext:string-to-octets text :external-format :utf-8))
         (result (make-array (length vector) :element-type '(unsigned-byte 8))))
    (dotimes (index (length vector) result)
      (setf (aref result index) (aref vector index)))))

(defun ct-write-bytes (path bytes)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output :if-exists :supersede
                                   :if-does-not-exist :create
                                   :element-type '(unsigned-byte 8))
    (loop for byte across bytes do (write-byte byte stream)))
  path)

(defun ct-png-bytes ()
  (ct-octets 137 80 78 71 13 10 26 10 0 0 0 13 73 72 68 82))

(test content-identity-locator-media-and-digest-contracts
  (is (content-id-p "art_1.2-abc"))
  (dolist (invalid '("" "." ".." "../escape" "a/b" "a b" "art\\x"))
    (is (not (content-id-p invalid))
        "content id ~S must be rejected" invalid))
  (is (content-media-type-p "text/plain"))
  (is (content-media-type-p "application/octet-stream"))
  (dolist (invalid (list "" "text/plain " (format nil "text/~Cplain" #\Tab)
                         (format nil "text/~Cplain" #\Newline)
                         (format nil "text/~Cplain" #\Return)))
    (is (not (content-media-type-p invalid))
        "media type ~S must be rejected" invalid))
  (is (content-digest-p "0123456789ABCDEF"))
  (is (content-digest-p "0123456789abcdef"))
  (dolist (invalid '("" "1234" "0123456789ABCDEG" 42))
    (is (not (content-digest-p invalid))
        "digest ~S must be rejected" invalid))
  (is (string= "artifact://abc" (make-artifact-locator "abc")))
  (is (artifact-locator-p "artifact://abc"))
  (is (not (artifact-locator-p "attachment://abc")))
  (is (string= "abc" (artifact-locator-id "artifact://abc")))
  (is (string= "abc" (artifact-locator-id "abc")))
  (signals invalid-artifact (make-artifact-locator "../bad"))
  (is (string= "attachment://att-1" (make-attachment-locator "att-1")))
  (is (attachment-locator-p "attachment://att-1"))
  (is (not (attachment-locator-p "artifact://att-1")))
  (is (string= "att-1" (attachment-locator-id "attachment://att-1")))
  (is (string= "att-1" (attachment-locator-id "att-1")))
  (signals invalid-attachment (make-attachment-locator "bad/id"))
  (is (string= (content-digest '(:a 1)) (content-digest '(:a 1))))
  (is (not (string= (content-digest '(:a 1)) (content-digest '(:a 2)))))
  (let* ((base (make-string 64 :initial-element #\x :element-type 'base-char))
         (characters (map 'string #'identity base)))
    (is (not (eq (type-of base) (type-of characters))))
    (is (string= (content-digest (list :content base))
                 (content-digest (list :content characters))))))

(test artifact-metadata-and-digest-contract
  (let* ((content "shared content")
         (digest (content-digest (list :content content)))
         (artifact (make-artifact :id "art-1"
                                  :kind :tool-output
                                  :size (length content)
                                  :digest digest
                                  :media-type "text/plain"
                                  :metadata (list :source :test))))
    (is (artifact-id-p (artifact-id artifact)))
    (is (artifact-media-type-p (artifact-media-type artifact)))
    (is (artifact-digest-p (artifact-digest artifact)))
    (is (string= "artifact://art-1" (artifact-locator artifact)))
    (is (artifact-locator-p (artifact-locator artifact)))
    (is (string= "art-1" (artifact-locator-id artifact)))
    (is (equal (artifact-to-plist artifact) (artifact-to-plist artifact)))
    (is (equal (list :source :test) (getf (artifact-to-plist artifact) :metadata)))
    (is (equal :tool-output (getf (artifact-reference artifact) :kind))))
  (let ((digest "0123456789ABCDEF"))
    (signals invalid-artifact
      (make-artifact :id "../bad" :kind :artifact :size 0 :digest digest))
    (signals invalid-artifact
      (make-artifact :id "art-1" :kind :artifact :locator "artifact://other"
                     :size 0 :digest digest))
    (signals invalid-artifact
      (make-artifact :id "art-1" :kind :artifact :media-type "text/plain "
                     :size 0 :digest digest))
    (signals invalid-artifact
      (make-artifact :id "art-1" :kind :artifact :size 0 :digest "not-a-digest"))
    (signals invalid-artifact
      (make-artifact :id "art-1" :kind :artifact :size -1 :digest digest))
    (signals invalid-artifact
      (make-artifact :id "art-1" :kind :artifact :size 0 :digest digest
                     :metadata '(:odd)))))

(test content-store-storage-resolution-missing-corrupt-and-cleanup
  (let* ((store (make-memory-content-store))
         (artifact (content-store-put store "memory payload"
                                      :kind :tool-output
                                      :metadata (list :source :test))))
    (is (string= (content-digest (list :content "memory payload"))
                 (artifact-digest artifact)))
    (is (string= (format nil "art-~A"
                         (string-downcase (artifact-digest artifact)))
                 (artifact-id artifact)))
    (is (string= "memory payload" (content-store-get store artifact)))
    (is (string= "memory payload"
                 (content-store-get store (artifact-id artifact))))
    (is (string= "memory payload"
                 (content-store-get store (artifact-locator artifact))))
    (is (content-store-exists-p store artifact))
    (is (eq artifact (content-store-put store "memory payload" :kind :other)))
    (is (content-store-delete store artifact))
    (is (not (content-store-exists-p store artifact)))
    (signals artifact-not-found (content-store-get store artifact))
    (is (not (content-store-delete store artifact))))
  (session-with-temp-dir (directory)
    (let* ((content-directory (merge-pathnames "content/" directory))
           (store (make-file-content-store :directory content-directory))
           (artifact (content-store-put store "file payload" :kind :tool-output))
           (locator (artifact-locator artifact)))
      (is (string= "file payload" (content-store-get store artifact)))
      (let ((reopened (make-file-content-store :directory content-directory))
            (content-path (merge-pathnames
                           (format nil "~A.content" (artifact-id artifact))
                           (uiop:ensure-directory-pathname (truename content-directory)))))
        (is (content-store-exists-p reopened locator))
        (is (string= "file payload" (content-store-get reopened locator)))
        (ct-write-bytes content-path (ct-utf8-bytes "tampered"))
        (signals artifact-corrupt (content-store-get reopened locator))
        (is (content-store-delete reopened artifact))
        (is (not (content-store-exists-p reopened locator)))
        (signals artifact-not-found (content-store-get reopened locator))))
    (is (null (uiop:directory-files (merge-pathnames "content/" directory) "*.content")))))

(test spill-policy-contract-and-validation
  (signals invalid-spill-policy
    (make-spill-policy :max-inline-bytes 0))
  (signals invalid-spill-policy
    (make-spill-policy :max-inline-bytes 10 :preview-bytes 11))
  (signals invalid-spill-policy
    (make-spill-policy :enabled-p :yes))
  (let* ((store (make-memory-content-store))
         (policy (make-spill-policy :max-inline-bytes 12 :preview-bytes 4))
         (content "0123456789abcdefghij"))
    (multiple-value-bind (artifact observation)
        (spill-content store content :policy policy)
      (is (typep artifact 'artifact))
      (is (string= content (content-store-get store artifact)))
      (is (search (artifact-locator artifact) observation))
      (is (search "0123" observation)))
    (multiple-value-bind (artifact observation)
        (spill-content store "small" :policy policy)
      (is (null artifact))
      (is (string= "small" observation)))))

(test attachment-identity-digest-and-store-contracts
  (let* ((bytes (ct-utf8-bytes "attachment payload"))
         (digest (octet-digest bytes))
         (attachment (make-attachment :id "att-1"
                                      :kind :file
                                      :media-type "application/octet-stream"
                                      :name "payload.bin"
                                      :size (length bytes)
                                      :digest digest
                                      :bytes bytes
                                      :metadata (list :source :test))))
    (is (attachment-id-p (attachment-id attachment)))
    (is (attachment-media-type-p (attachment-media-type attachment)))
    (is (attachment-digest-p (attachment-digest attachment)))
    (is (attachment-locator-p (attachment-locator attachment)))
    (is (string= "attachment://att-1" (attachment-locator attachment)))
    (is (string= "att-1" (attachment-locator-id attachment)))
    (is (equalp bytes (attachment-bytes attachment)))
    (is (equal :test (getf (attachment-metadata attachment) :source)))
    (signals invalid-attachment
      (make-attachment :id "att-bad" :kind :file :media-type "text/plain"
                       :size (length bytes) :digest (octet-digest (ct-utf8-bytes "other"))
                       :bytes bytes))
    (signals invalid-attachment
      (make-attachment :id "att-bad" :kind :file :media-type "text/plain"
                       :size (length bytes) :digest "not-a-digest" :bytes bytes))
    (signals invalid-attachment
      (make-attachment :id "bad/id" :kind :file :media-type "text/plain"
                       :size (length bytes) :digest digest :bytes bytes)))
  (let* ((store (make-attachment-store))
         (bytes (ct-utf8-bytes "stored attachment"))
         (attachment (attachment-store-ingest-bytes store bytes :kind :file :name "a.bin")))
    (is (attachment-store-exists-p store (attachment-id attachment)))
    (is (attachment-store-exists-p store (attachment-locator attachment)))
    (is (eq attachment (attachment-store-find store (attachment-locator attachment))))
    (is (equalp bytes (attachment-store-get store (attachment-locator attachment))))
    (is (= 1 (attachment-store-count store)))
    (is (= (length bytes) (attachment-store-total-bytes store)))
    (signals attachment-not-found (attachment-store-get store "att-missing"))
    (attachment-store-clear store)
    (is (= 0 (attachment-store-count store)))
    (is (not (attachment-store-exists-p store (attachment-locator attachment))))))

(test attachment-file-store-persistence-corruption-and-cleanup
  (session-with-temp-dir (directory)
    (let* ((attachment-directory (merge-pathnames "attachments/" directory))
           (store (make-attachment-store :directory attachment-directory))
           (bytes (ct-utf8-bytes "persisted attachment"))
           (attachment (attachment-store-ingest-bytes store bytes
                                                      :kind :file
                                                      :name "persist.bin"))
           (locator (attachment-locator attachment)))
      (is (attachment-store-exists-p store locator))
      (let ((reopened (make-attachment-store :directory attachment-directory)))
        (is (= 1 (attachment-store-count reopened)))
        (is (equalp bytes (attachment-store-get reopened locator)))
        (attachment-store-clear reopened)
        (is (= 0 (attachment-store-count reopened)))
        (is (not (attachment-store-exists-p reopened locator)))
        (is (null (uiop:directory-files attachment-directory "*.meta")))
        (is (null (uiop:directory-files attachment-directory "*.bytes"))))
      ;; Corrupt persisted bytes must fail closed with ATTACHMENT-CORRUPT.
      (let* ((delta-store (make-attachment-store :directory attachment-directory))
             (delta (attachment-store-ingest-bytes
                     delta-store (ct-utf8-bytes "second attachment")
                     :kind :file :name "delta.bin")))
        (declare (ignore delta))
        (let ((bytes-path (merge-pathnames
                           (format nil "~A.bytes" (attachment-id attachment))
                           attachment-directory)))
          (is (not (probe-file bytes-path))))
        (let ((stored (car (uiop:directory-files attachment-directory "*.bytes"))))
          (is (not (null stored)))
          (ct-write-bytes stored (ct-utf8-bytes "corrupted bytes"))
          (signals attachment-corrupt
            (make-attachment-store :directory attachment-directory)))))))

(test attachment-file-store-corrupt-metadata-fails-closed
  (session-with-temp-dir (directory)
    (let* ((attachment-directory (merge-pathnames "attachments/" directory))
           (store (make-attachment-store :directory attachment-directory)))
      (attachment-store-ingest-bytes store (ct-utf8-bytes "metadata source")
                                     :kind :file :name "meta.bin")
      (let ((meta (car (uiop:directory-files attachment-directory "*.meta"))))
        (is (not (null meta)))
        (with-open-file (stream meta :direction :output :if-exists :supersede
                                     :if-does-not-exist :create
                                     :external-format :utf-8)
          (write-string "(:id \"att-1\" :kind :file)" stream))
        (signals attachment-corrupt
          (make-attachment-store :directory attachment-directory))))))

(test content-package-boundary-and-compatibility-package
  (dolist (symbol-name '("ARTIFACT" "MAKE-ARTIFACT" "CONTENT-STORE" "MAKE-MEMORY-CONTENT-STORE"
                         "MAKE-FILE-CONTENT-STORE" "SPILL-CONTENT" "MAKE-ATTACHMENT-STORE"
                         "ATTACHMENT-STORE-INGEST-BYTES" "CONTENT-ID-P" "ARTIFACT-LOCATOR-ID"
                         "ATTACHMENT-LOCATOR-ID" "ARTIFACT-CORRUPT" "ATTACHMENT-CORRUPT"))
    (is (symbolp (find-symbol symbol-name :ailh-content))
        "shared content package must export ~A" symbol-name))
  (let ((compat (find-package :ailh-attachments))
        (content (find-package :ailh-content)))
    (is (not (null compat)))
    (is (not (null content)))
    (is (eq (find-symbol "ATTACHMENT-STORE" :ailh-attachments)
            (find-symbol "ATTACHMENT-STORE" :ailh-content)))
    (is (eq (find-symbol "INVALID-ATTACHMENT" :ailh-attachments)
            (find-symbol "INVALID-ATTACHMENT" :ailh-content)))))
