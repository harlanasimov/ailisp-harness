(in-package #:ailh-tests)

(in-suite :ailh-multimodal-m25)

(defun m25m-octets (&rest values)
  (make-array (length values) :element-type '(unsigned-byte 8)
                              :initial-contents values))

(defun m25m-utf8-bytes (text)
  (let* ((vector (sb-ext:string-to-octets text :external-format :utf-8))
         (result (make-array (length vector) :element-type '(unsigned-byte 8))))
    (dotimes (index (length vector) result)
      (setf (aref result index) (aref vector index)))))

(defun m25m-png-bytes (&optional padding)
  (let* ((header (m25m-octets 137 80 78 71 13 10 26 10 0 0 0 13 73 72 68 82))
         (extra (or padding 0))
         (result (make-array (+ (length header) extra)
                             :element-type '(unsigned-byte 8)
                             :initial-element 0)))
    (replace result header)
    result))

(defun m25m-write-bytes (path bytes)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output :if-exists :supersede
                                   :if-does-not-exist :create
                                   :element-type '(unsigned-byte 8))
    (loop for byte across bytes do (write-byte byte stream)))
  path)

(defun m25m-webp-bytes ()
  (let ((bytes (m25m-utf8-bytes "RIFF....WEBP")))
    bytes))

(defun m25m-make-text-block (text)
  (make-text-block text))

(test m25m-base64-media-sniffing-and-bounds
  (let ((bytes (m25m-octets 0 1 2 3 254 255)))
    (is (string= "AAECA/7/" (base64-encode-bytes bytes)))
    (is (equalp bytes (base64-decode-string "AAECA/7/")))
    (is (string= "aGVsbG8=" (base64-encode-bytes (m25m-utf8-bytes "hello"))))
    (is (string= "hello"
                 (sb-ext:octets-to-string
                  (base64-decode-string (format nil "aGVs bG8=~%")) :external-format :utf-8)))
    (is (= 16 (length (octet-digest bytes))))
    (is (string= (octet-digest bytes) (octet-digest (copy-seq bytes))))
    (is (not (string= (octet-digest bytes) (octet-digest (m25m-octets 0 1))))))
  (signals invalid-attachment (base64-encode-bytes "not-bytes"))
  (signals invalid-attachment (base64-encode-bytes (vector 256)))
  (signals invalid-attachment (base64-decode-string "abc"))
  (signals invalid-attachment (base64-decode-string "!!!!"))
  (signals invalid-attachment (base64-decode-string "AA=A"))
  (signals invalid-attachment (base64-decode-string "A=AA"))
  (signals invalid-attachment (base64-decode-string 42))
  (is (string= "image/png" (image-media-type-from-bytes (m25m-png-bytes))))
  (is (string= "image/jpeg"
               (image-media-type-from-bytes
                (m25m-octets 255 216 255 224 0 16 74 70 73 70))))
  (is (string= "image/gif"
               (image-media-type-from-bytes
                (m25m-utf8-bytes "GIF89a...."))))
  (is (string= "image/webp"
               (image-media-type-from-bytes
                (m25m-webp-bytes))))
  (is (null (image-media-type-from-bytes (m25m-utf8-bytes "plain text"))))
  (is (string= "image/jpeg" (media-type-from-filename "photo.JPG")))
  (is (string= "application/pdf" (media-type-from-filename "doc.pdf")))
  (is (string= "application/octet-stream" (media-type-from-filename "blob.bin")))
  (is (supported-image-media-type-p "image/webp"))
  (is (not (supported-image-media-type-p "image/svg+xml"))))

(test m25m-store-ingestion-dedup-bounds-and-persistence
  (session-with-temp-dir (directory)
    (let* ((store (make-attachment-store))
           (png (m25m-png-bytes 4))
           (attachment (attachment-store-ingest-bytes
                        store png :kind :image :name "chart.png"
                        :metadata '(:alt-text "chart"))))
      (is (attachment-image-p attachment))
      (is (string= "image/png" (attachment-media-type attachment)))
      (is (string= "chart.png" (attachment-name attachment)))
      (is (search "att-" (attachment-id attachment)))
      (is (string= (format nil "attachment://~A" (attachment-id attachment))
                   (attachment-locator attachment)))
      (is (= 1 (attachment-store-count store)))
      (is (= (length png) (attachment-store-total-bytes store)))
      (is (attachment-store-exists-p store (attachment-locator attachment)))
      (is (equalp png (attachment-store-get store (attachment-id attachment))))
      (is (eq attachment (attachment-store-find store (attachment-locator attachment))))
      (is (eq attachment (attachment-store-ingest-bytes store (copy-seq png)
                                                       :kind :image)))
      (is (= 1 (attachment-store-count store)))
      (is (equal '(:alt-text "chart") (attachment-metadata attachment)))
      (let ((copy (attachment-bytes attachment)))
        (setf (aref copy 0) 0)
        (is (= 137 (aref (attachment-bytes attachment) 0))))
      (signals attachment-not-found (attachment-store-get store "attachment://missing"))
      (signals attachment-not-found (attachment-store-get-attachment store "att-missing")))
    (let ((store (make-attachment-store :max-files 2
                                        :max-image-bytes 32
                                        :max-file-bytes 8
                                        :max-total-bytes 24)))
      (attachment-store-ingest-bytes store (m25m-utf8-bytes "12345678")
                                     :kind :file :name "a.bin")
      (attachment-store-ingest-bytes store (m25m-utf8-bytes "abcdefgh")
                                     :kind :file :name "b.bin")
      (signals attachment-limit-exceeded
        (attachment-store-ingest-bytes store (m25m-utf8-bytes "third")
                                       :kind :file :name "c.bin")))
    (let ((image-store (make-attachment-store :max-files 4
                                              :max-image-bytes 20
                                              :max-file-bytes 8
                                              :max-total-bytes 20)))
      (signals attachment-limit-exceeded
        (attachment-store-ingest-bytes image-store (m25m-png-bytes 5)
                                       :kind :image :name "big.png"))
      (signals invalid-attachment
        (attachment-store-ingest-bytes image-store (m25m-utf8-bytes "plain")
                                       :kind :image :name "bad.png"))
      (signals attachment-limit-exceeded
        (attachment-store-ingest-bytes image-store (m25m-utf8-bytes "123456789")
                                       :kind :file :name "too-big.bin"))
      (let ((png (m25m-png-bytes 0)))
        (is (typep (attachment-store-ingest-bytes image-store png :kind :image
                                                  :name "ok.png")
                   'attachment))
        (signals attachment-limit-exceeded
          (attachment-store-ingest-bytes image-store (m25m-utf8-bytes "12345678")
                                         :kind :file :name "total.bin"))))
    (let ((tiny (make-attachment-store :max-image-bytes 4 :max-file-bytes 4
                                       :max-total-bytes 16)))
      (signals attachment-limit-exceeded
        (attachment-store-ingest-bytes tiny (m25m-png-bytes 0)
                                       :kind :image :name "small.png")))
    (let* ((store (make-attachment-store :max-image-bytes 200))
           (png (m25m-png-bytes 4)))
      (attachment-store-ingest-bytes store png :kind :image :name "p.png")
      (signals invalid-attachment
        (attachment-store-ingest-bytes store png :kind :file :name "p.bin"))
      (signals invalid-attachment
        (attachment-store-ingest-bytes store png :kind :image
                                       :name "p.png" :media-type "image/jpeg"))
      (signals invalid-attachment
        (attachment-store-ingest-bytes store png :kind :image
                                       :name "p.png" :media-type "image/svg+xml")))
    (let* ((file (merge-pathnames "sample.bin" directory))
           (image (merge-pathnames "picture.png" directory))
           (store-in (make-attachment-store))
           (persist-dir (merge-pathnames "attachments/" directory))
           (store-out (make-attachment-store :directory persist-dir)))
      (m25m-write-bytes file (m25m-utf8-bytes "binary data"))
      (m25m-write-bytes image (m25m-png-bytes 8))
      (let ((file-att (attachment-store-ingest-file store-in file))
            (image-att (attachment-store-ingest-file store-in image)))
        (is (attachment-file-p file-att))
        (is (string= "application/octet-stream" (attachment-media-type file-att)))
        (is (attachment-image-p image-att))
        (is (string= "sample.bin"
                     (file-namestring
                      (truename (merge-pathnames "sample.bin" directory)))))
        (let ((persisted (attachment-store-ingest-file store-in image :kind :image)))
          (is (eq image-att persisted)))
        (attachment-store-ingest-bytes store-out
                                       (attachment-bytes file-att)
                                       :kind :file :name "sample.bin")
        (let ((reloaded (make-attachment-store :directory persist-dir)))
          (is (= 1 (attachment-store-count reloaded)))
          (is (attachment-store-exists-p reloaded (attachment-locator file-att)))
          (is (equalp (attachment-bytes file-att)
                      (attachment-store-get reloaded (attachment-locator file-att))))
          (attachment-store-clear reloaded)
          (is (= 0 (attachment-store-count reloaded)))
          (is (not (attachment-store-exists-p reloaded
                                              (attachment-locator file-att))))))
      (signals invalid-attachment
        (attachment-store-ingest-file store-in
                                      (merge-pathnames "missing.bin" directory)))
      (signals invalid-attachment
        (attachment-store-ingest-file store-in file :kind :image))
      (signals invalid-attachment
        (make-attachment-store :max-files 0)))))

(test m25m-block-conversion-and-model-session-roundtrip
  (let* ((store (make-attachment-store))
         (image (attachment-store-ingest-bytes store (m25m-png-bytes 2)
                                               :kind :image :name "chart.png"))
         (file (attachment-store-ingest-bytes store (m25m-utf8-bytes "hello")
                                              :kind :file :name "notes.txt"
                                              :media-type "text/plain"))
         (image-block (attachment-to-image-block image :alt-text "chart alt"))
         (file-block (attachment-to-file-block file)))
    (is (string= "attachment://" (subseq (image-block-uri image-block) 0 13)))
    (is (string= "chart alt" (image-block-alt-text image-block)))
    (is (string= (base64-encode-bytes (m25m-png-bytes 2))
                 (image-block-data image-block)))
    (is (string= "notes.txt" (file-block-name file-block)))
    (is (= 5 (file-block-size file-block)))
    (is (string= (octet-digest (m25m-utf8-bytes "hello"))
                 (file-block-digest file-block)))
    (is (string= (base64-encode-bytes (m25m-utf8-bytes "hello"))
                 (file-block-data file-block)))
    (is (null (image-block-data (attachment-to-image-block
                                 image :include-data nil))))
    (signals invalid-attachment (attachment-to-image-block file))
    (signals invalid-attachment (attachment-to-file-block image))
    (let* ((message (make-user-message-from-blocks
                     (list (m25m-make-text-block "describe")
                           image-block file-block)))
           (request-a (make-completion-request
                       :model "m"
                       :messages (list (make-user-message "describe" :content-blocks
                                                          (list image-block file-block)))))
           (request-b (make-completion-request
                       :model "m"
                       :messages (list (make-user-message "describe" :content-blocks
                                                          (list (make-image-block
                                                                 (image-block-uri image-block)
                                                                 :media-type "image/png"
                                                                 :data nil)))))))
      (is (string= "describe" (message-content message)))
      (is (equal '(:text :image :file)
                 (mapcar #'content-block-kind (message-content-blocks message))))
      (is (not (string= (completion-request-digest request-a)
                        (completion-request-digest request-b))))
      (signals invalid-llm-message
        (make-user-message-from-blocks
         (list (make-image-block "" :media-type "image/png"))))
      (signals invalid-llm-message
        (make-user-message-from-blocks
         (list (make-image-block (image-block-uri image-block)
                                 :media-type "image/png" :data ""))))
      (signals invalid-llm-message
        (make-message :system "x"
                      :content-blocks (list (make-image-block "attachment://x"))))
      (let* ((message (make-user-message
                       "look"
                       :content-blocks
                       (list image-block file-block)))
             (log (make-session-log
                   :events (list (make-message-event :message message))))
             (decoded (decode-session-log (encode-session-log log)))
             (blocks (message-content-blocks
                      (message-event-message
                       (first (session-log-events decoded))))))
        (is (= 2 (length blocks)))
        (is (string= (base64-encode-bytes (m25m-png-bytes 2))
                     (image-block-data (first blocks))))
        (is (string= (base64-encode-bytes (m25m-utf8-bytes "hello"))
                     (file-block-data (second blocks))))
        (is (string= (image-block-uri image-block)
                     (image-block-uri (first blocks))))))))

(test m25m-provider-multimodal-payloads
  (let* ((image (make-image-block "attachment://att-img"
                                  :media-type "image/png"
                                  :alt-text "chart"
                                  :data "iVBORw0KGgo="))
         (file (make-file-block "attachment://att-file"
                                :media-type "text/plain"
                                :name "notes.txt"
                                :size 5
                                :digest "abc"
                                :data "aGVsbG8="))
         (uri-image (make-image-block "attachment://att-uri"
                                      :media-type "image/jpeg"))
         (uri-file (make-file-block "attachment://att-uri-file"
                                    :media-type "application/pdf"
                                    :name "doc.pdf"
                                    :size 42))
         (request (make-completion-request
                   :model "deepseek-chat"
                   :messages (list (make-user-message
                                    "analyze"
                                    :content-blocks (list image file))))))
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response
                          stream :status 200
                          :headers '(("Content-Type" . "application/json"))
                          :body "{\"model\":\"deepseek-chat\",\"content\":[{\"type\":\"text\",\"text\":\"ok\"}],\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}")))
      (let ((provider (%deepseek-provider :server server)))
        (provider-complete provider request)
        (let* ((wire (%request-json (first (mock-server-requests server))))
               (user (first (json-array-items (%json-get wire "messages"))))
               (content (%json-get user "content")))
          (is (json-array-p content))
          (let ((parts (json-array-items content)))
            (is (= 3 (length parts)))
            (is (string= "text" (%json-get (first parts) "type")))
            (is (string= "analyze" (%json-get (first parts) "text")))
            (is (string= "image" (%json-get (second parts) "type")))
            (is (string= "base64"
                         (%json-get (second parts) "source" "type")))
            (is (string= "image/png"
                         (%json-get (second parts) "source" "media_type")))
            (is (string= "iVBORw0KGgo="
                         (%json-get (second parts) "source" "data")))
            (is (string= "document" (%json-get (third parts) "type")))
            (is (string= "base64"
                         (%json-get (third parts) "source" "type")))
            (is (string= "text/plain"
                         (%json-get (third parts) "media_type")))
            (is (string= "notes.txt" (%json-get (third parts) "title"))))
          (provider-complete
           provider
           (make-completion-request
            :model "deepseek-chat"
            :messages (list (make-user-message
                             "uri"
                             :content-blocks (list uri-image uri-file)))))
          (let* ((wire (%request-json (second (mock-server-requests server))))
                 (user (first (json-array-items (%json-get wire "messages"))))
                 (parts (json-array-items (%json-get user "content"))))
            (is (string= "url"
                         (%json-get (second parts) "source" "type")))
            (is (string= "attachment://att-uri"
                         (%json-get (second parts) "source" "url")))
            (is (string= "url"
                         (%json-get (third parts) "source" "type")))
            (is (string= "attachment://att-uri-file"
                         (%json-get (third parts) "source" "url"))))))))
  (with-mock-server (server
                     (lambda (request stream)
                       (declare (ignore request))
                       (mock-write-response
                        stream :status 200
                        :headers '(("Content-Type" . "application/json"))
                        :body (%openai-json-response :content "ok" :model "gpt-test"))))
    (let ((provider (%openai-provider :server server))
          (image (make-image-block "attachment://att-img"
                                   :media-type "image/png"
                                   :data "iVBORw0KGgo="))
          (file (make-file-block "attachment://att-file"
                                 :media-type "text/plain"
                                 :name "notes.txt"
                                 :size 5
                                 :data "aGVsbG8="))
          (uri-file (make-file-block "attachment://att-uri-file"
                                     :media-type "application/pdf"
                                     :name "doc.pdf"
                                     :size 42)))
      (provider-complete
       provider
       (make-completion-request
        :model "gpt-test"
        :messages (list (make-user-message
                         "analyze"
                         :content-blocks (list image file)))))
      (let* ((wire (%request-json (first (mock-server-requests server))))
             (user (first (json-array-items (%json-get wire "messages"))))
             (parts (json-array-items (%json-get user "content"))))
        (is (= 3 (length parts)))
        (is (string= "text" (%json-get (first parts) "type")))
        (is (string= "image_url" (%json-get (second parts) "type")))
        (is (string= "data:image/png;base64,iVBORw0KGgo="
                     (%json-get (second parts) "image_url" "url")))
        (is (string= "file" (%json-get (third parts) "type")))
        (is (string= "notes.txt" (%json-get (third parts) "file" "filename")))
        (is (string= "data:text/plain;base64,aGVsbG8="
                     (%json-get (third parts) "file" "file_data"))))
      (provider-complete
       provider
       (make-completion-request
        :model "gpt-test"
        :messages (list (make-user-message
                         "file"
                         :content-blocks (list uri-file)))))
      (let* ((wire (%request-json (second (mock-server-requests server))))
             (user (first (json-array-items (%json-get wire "messages"))))
             (parts (json-array-items (%json-get user "content"))))
        (is (= 2 (length parts)))
        (is (string= "text" (%json-get (first parts) "type")))
        (is (string= "file" (%json-get (first parts) "text")))
        (is (search "[file attachment: doc.pdf"
                    (%json-get (second parts) "text")))))))

(test m25m-cli-multimodal-attachments-and-errors
  (m21-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (outside (merge-pathnames "outside/" directory))
           (png (m25m-png-bytes 4)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist outside)
      (m25m-write-bytes (merge-pathnames "chart.png" workspace) png)
      (m25m-write-bytes (merge-pathnames "chart-copy.png" workspace) png)
      (m25m-write-bytes (merge-pathnames "notes.bin" workspace)
                        (m25m-utf8-bytes "binary notes"))
      (m25m-write-bytes (merge-pathnames "plain.txt" workspace)
                        (m25m-utf8-bytes "not an image"))
      (m25m-write-bytes (merge-pathnames "secret.png" outside) png)
      (let* ((provider
               (make-fake-provider
                :id :fake
                :responses '("chat ok")
                :stream-responses
                (list (list :deltas '("ok") :finish-reason :stop)
                      (list :deltas '("ok") :finish-reason :stop))))
             (profile (m21-make-profile provider :workspace-root workspace)))
        (unwind-protect
             (progn
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "run" "--json" "--stream"
                          "--image" "chart.png" "--file" "notes.bin"
                          "describe attachments")
                    :profile profile)
                 (is (= 0 code) "multimodal run failed: ~A" error)
                 (let* ((lines (m22-json-lines output))
                        (events (remove-if-not
                                 (lambda (line)
                                   (string= "attachment.ingested"
                                            (json-object-get line "type")))
                                 lines)))
                   (is (= 2 (length events)))
                   (is (some (lambda (event)
                               (let ((data (json-object-get event "data")))
                                 (and (equal "image" (json-object-get data "kind"))
                                      (equal "image/png"
                                             (json-object-get data "media_type"))
                                      (stringp (json-object-get data "attachment_id")))))
                             events))
                   (is (some (lambda (event)
                               (let ((data (json-object-get event "data")))
                                 (equal "file" (json-object-get data "kind"))))
                             events)))
                 (let* ((call (first (fake-provider-calls provider)))
                        (messages (completion-request-messages (getf call :request)))
                        (user (find :user messages :key #'message-role))
                        (blocks (message-content-blocks user)))
                   (is (string= "describe attachments" (message-content user)))
                   (is (= 2 (length blocks)))
                   (is (string= "image/png"
                                (image-block-media-type (first blocks))))
                   (is (string= (base64-encode-bytes png)
                                (image-block-data (first blocks))))
                   (is (string= "notes.bin"
                                (file-block-name (second blocks))))
                   (is (string= "file" (string-downcase
                                        (symbol-name
                                         (content-block-kind (second blocks))))))))
               (fake-provider-clear-calls provider)
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "run" "--json" "--stream" "--image" "plain.txt"
                          "reject")
                    :profile profile)
                 (declare (ignore output))
                 (is (not (zerop code)))
                 (is (search "Attachment" error)))
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "run" "--json" "--stream"
                          "--image" "../outside/secret.png" "outside")
                    :profile profile)
                 (declare (ignore output))
                 (is (not (zerop code)))
                 (is (search "Attachment" error)))
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "run" "--json" "--stream" "--attach" "plain.txt"
                          "text attachment still works")
                    :profile profile)
                 (declare (ignore output error))
                 (is (= 0 code))
                 (let* ((call (first (fake-provider-calls provider)))
                        (messages (completion-request-messages (getf call :request)))
                        (user (find :user messages :key #'message-role)))
                   (is (search "not an image" (message-content user)))
                   (is (null (message-content-blocks user)))))
               (fake-provider-clear-calls provider)
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "run" "--json" "--stream"
                          "--image" "chart.png" "--image" "chart.png"
                          "--image" "chart-copy.png"
                          "dedup")
                    :profile profile)
                 (declare (ignore error))
                 (is (= 0 code))
                 (let* ((lines (m22-json-lines output))
                        (events (remove-if-not
                                 (lambda (line)
                                   (string= "attachment.ingested"
                                            (json-object-get line "type")))
                                 lines))
                        (call (first (fake-provider-calls provider)))
                        (messages (completion-request-messages (getf call :request)))
                        (user (find :user messages :key #'message-role)))
                   (is (= 1 (length events)))
                   (is (= 1 (length (message-content-blocks user))))))
               (fake-provider-clear-calls provider)
               (multiple-value-bind (code output error)
                   (m21-cli-run
                    (list "chat" "--image" "chart.png")
                    :profile profile
                    :input (make-string-input-stream
                            (format nil "first chat prompt~%second chat prompt~%/quit~%")))
                 (declare (ignore output))
                 (is (= 0 code) "chat multimodal failed: ~A" error)
                 (let* ((calls (fake-provider-calls provider))
                        (first-user
                          (find :user
                                (completion-request-messages
                                 (getf (first calls) :request))
                                :key #'message-role))
                        (second-user
                          (car (last (remove-if-not
                                      (lambda (message)
                                        (eq :user (message-role message)))
                                      (completion-request-messages
                                       (getf (second calls) :request)))))))
                   (is (= 2 (length calls)))
                   (is (= 1 (length (message-content-blocks first-user))))
                   (is (string= "image/png"
                                (image-block-media-type
                                 (first (message-content-blocks first-user)))))
                   (is (null (message-content-blocks second-user))))))
          (ignore-errors (runtime-close (headless-profile-runtime profile))))))))

(test m25m-control-host-content-blocks
  (m21-with-temp-dir (workspace)
    (let* ((provider (make-fake-provider :id :fake :responses '("described")))
           (host nil) (runtime nil) (context nil))
      (multiple-value-setq (host runtime context)
        (m21-make-runtime-host provider :workspace-root workspace))
      (unwind-protect
           (progn
             (control-host-create-agent host :id "img-agent"
                                        :provider-id :fake
                                        :model "fake-model")
             (let* ((image (make-image-block "attachment://att-1"
                                             :media-type "image/png"
                                             :alt-text "chart"
                                             :data "iVBORw0KGgo="))
                    (file (make-file-block "attachment://att-2"
                                           :media-type "text/plain"
                                           :name "notes.txt" :size 5
                                           :data "aGVsbG8="))
                    (summary (control-host-prompt
                              host "img-agent" "describe"
                              :wait t
                              :content-blocks (list image file))))
               (is (eq :completed (getf summary :status)))
               (let* ((call (first (fake-provider-calls provider)))
                      (messages (completion-request-messages
                                 (getf call :request)))
                      (user (find :user messages :key #'message-role))
                      (blocks (message-content-blocks user)))
                 (is (string= "describe" (message-content user)))
                 (is (= 2 (length blocks)))
                 (is (string= "chart" (image-block-alt-text (first blocks))))
                 (is (string= "notes.txt" (file-block-name (second blocks))))))
             (let* ((response
                      (control-host-call
                       host :agent/prompt
                       :params
                       (list :agent-id "img-agent"
                             :prompt "wire image"
                             :wait t
                             :content-blocks
                             (list (list :type :image
                                         :uri "attachment://wire-1"
                                         :media-type "image/png"
                                         :alt-text "wire"
                                         :data "iVBORw0KGgo=")
                                   (list :type :file
                                         :uri "attachment://wire-2"
                                         :media-type "text/plain"
                                         :name "wire.txt"
                                         :size 5
                                         :data "aGVsbG8=")))))
                    (response-error
                      (control-host-call
                       host :agent/prompt
                       :params
                       (list :agent-id "img-agent"
                             :prompt "bad"
                             :content-blocks
                             (list (list :type :unknown))))))
               (is (eq t (getf response :ok)))
               (is (eq :invalid-request (getf (getf response-error :error) :code))))
             (let* ((call (second (fake-provider-calls provider)))
                    (messages (completion-request-messages (getf call :request)))
                    (user (car (last (remove-if-not
                                      (lambda (message)
                                        (eq :user (message-role message)))
                                      messages))))
                    (blocks (message-content-blocks user)))
               (is (= 2 (length blocks)))
               (is (string= "attachment://wire-1" (image-block-uri (first blocks))))
               (is (string= "wire.txt" (file-block-name (second blocks))))))
        (ignore-errors (runtime-close runtime))))))

(test m25m-read-image-tool-guarded-pipeline
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (outside (merge-pathnames "outside/" directory))
           (context (make-context))
           (runtime nil)
           (png (m25m-png-bytes 2)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist outside)
      (m25m-write-bytes (merge-pathnames "chart.png" workspace) png)
      (m25m-write-bytes (merge-pathnames "notes.txt" workspace)
                        (m25m-utf8-bytes "plain"))
      (m25m-write-bytes (merge-pathnames "secret.png" outside) png)
      (unwind-protect
           (let* ((runtime (setf runtime (m20-make-runtime context workspace)))
                  (store (runtime-attachment-store runtime)))
             (is (member :read_image (tool-registry-ids
                                      (runtime-tool-registry runtime))))
             (let ((permission
                     (tool-executor-find-permission
                      (runtime-tool-executor runtime) :read_image)))
               (is (eq :low (tool-permission-risk-level permission)))
               (is (not (tool-permission-requires-approval-p permission))))
             (let* ((json (m20-call runtime context :read_image
                                    '(:path "chart.png" :alt-text "demo")))
                    (decoded (json-decode json))
                    (locator (json-object-get decoded "locator")))
               (is (string= "image" (json-object-get decoded "kind")))
               (is (string= "image/png" (json-object-get decoded "media_type")))
               (is (string= "chart.png" (json-object-get decoded "name")))
               (is (string= "demo" (json-object-get decoded "alt_text")))
               (is (search "attachment://" locator))
               (is (attachment-store-exists-p store locator))
               (is (equalp png (attachment-store-get store locator))))
             (signals builtin-tool-error
               (m20-call runtime context :read_image '(:path "notes.txt")))
             (signals tool-permission-denied
               (m20-call runtime context :read_image
                         '(:path "../outside/secret.png")))
             #+sbcl
             (progn
               (sb-posix:symlink (namestring (merge-pathnames "secret.png" outside))
                                 (namestring (merge-pathnames "link.png" workspace)))
               (signals tool-permission-denied
                 (m20-call runtime context :read_image '(:path "link.png"))))
             (signals invalid-tool-arguments
               (m20-call runtime context :read_image
                         '(:path "chart.png" :alt-text 42))))
        (ignore-errors (and runtime (runtime-close runtime))))
      (let* ((small-context (make-context))
             (config (runtime-config-from-profile-plist
                      (list :id "m25m-small"
                            :workspace-root (namestring workspace)
                            :workspace-directory (namestring workspace)
                            :sandbox-mode :workspace-write
                            :approval-policy :ask)
                      :base-directory workspace :id "m25m-small"))
             (store (make-attachment-store :max-image-bytes 8))
             (runtime (make-runtime
                       :context small-context
                       :config config
                       :service-registry
                       (make-test-runtime-services
                        small-context config
                        :attachment-store store))))
        (unwind-protect
             (progn
               (is (eq store (runtime-attachment-store runtime)))
               (let ((effective (runtime-effective-config runtime))
                     (schema (runtime-config-schema)))
                 (is (not (null (getf effective :attachments))))
                 (is (find :attachment-directory (getf schema :top-level)
                           :key (lambda (entry) (getf entry :key))))
                 (is (find :attachment-max-image-bytes (getf schema :top-level)
                           :key (lambda (entry) (getf entry :key)))))
               (signals builtin-tool-error
                 (m20-call runtime small-context :read_image
                           '(:path "chart.png"))))
          (ignore-errors (runtime-close runtime)))))))

(test m25m-rfc0002-extended-blocks-session-recorded-and-capabilities
  (let* ((image (make-image-block "artifact://frame" :media-type "image/png"))
         (audio (make-audio-block "artifact://audio"
                                  :media-type "audio/wav"
                                  :format "wav"
                                  :mode :input
                                  :transcript "hello"
                                  :duration 1.25
                                  :speaker-id "spk-1"
                                  :data "UklGRg=="))
         (video (make-video-block
                 (list (make-video-frame 0.0 image :metadata '(:label "start"))
                       (make-video-frame 1.0 (make-image-block "artifact://frame-2")))
                 :duration 2.0
                 :uri "artifact://video"))
         (document (make-document-block "attachment://doc"
                                        :media-type "application/pdf"
                                        :filename "report.pdf"
                                        :size 42
                                        :digest "dig"
                                        :text-extraction "summary"
                                        :data "JVBERg=="))
         (json (make-json-block '(:ticker "AAPL" :score 0.75)
                                :schema '(:type "object")))
         (refusal (make-refusal-block "cannot"))
         (untrusted (make-untrusted-text-block "external text" :source "web"))
         (tool-result (make-tool-result-block
                       :tool-call-id "c1" :name :echo
                       :content (list (make-text-block "ok")
                                      (make-json-block '(:ok t)))
                       :metadata '(:duration 1)))
         (blocks (list audio video document json refusal untrusted tool-result))
         (messages
           (list (make-assistant-message-from-blocks blocks)
                 (make-message :tool "tool output"
                               :tool-call-id "c1" :tool-name :echo
                               :content-blocks (list tool-result))))
         (log (make-session-log
               :events (mapcar (lambda (message)
                                 (make-message-event :message message))
                               messages)))
         (decoded (decode-session-log (encode-session-log log)))
         (decoded-blocks (message-content-blocks
                          (message-event-message
                           (first (session-log-events decoded))))))
    (is (equal '(:audio :video :document :json :refusal :untrusted-text
                 :tool-result)
               (mapcar #'content-block-kind decoded-blocks)))
    (is (string= "wav" (audio-block-format (first decoded-blocks))))
    (is (string= "hello" (audio-block-transcript (first decoded-blocks))))
    (is (= 2 (length (video-block-frames (second decoded-blocks)))))
    (is (string= "summary"
                 (document-block-text-extraction (third decoded-blocks))))
    (is (equal '(:ticker "AAPL" :score 0.75)
               (json-block-value (fourth decoded-blocks))))
    (is (string= "cannot" (refusal-block-text (fifth decoded-blocks))))
    (is (string= "web" (untrusted-text-block-source (sixth decoded-blocks))))
    (is (string= "c1"
                 (tool-result-block-tool-call-id (seventh decoded-blocks))))
    (is (equal '(:ok t)
               (json-block-value
                (second (tool-result-block-content (seventh decoded-blocks)))))))
  (let* ((inner
           (make-fake-provider
            :id :fake
            :responses
            (list
             (list :content-blocks
                   (list (list :audio-block :uri "artifact://audio"
                               :format "wav" :transcript "hello" :data "UklGRg==")
                         (list :video-block
                               :frames (list (list :timestamp 0
                                                   :image (list :image-block
                                                                :uri "artifact://frame"))))
                         (list :document-block :uri "attachment://doc"
                               :filename "report.pdf" :text-extraction "summary")
                         (list :json-block :value '(:ok t))
                         (list :refusal-block :text "cannot")
                         (list :untrusted-text-block :text "external" :source "web")
                         (list :tool-result-block :tool-call-id "c1"
                               :content (list (list :text-block :text "ok"))))))))
         (recorder (make-recording-provider :inner inner :id :fake))
         (replay (make-replay-provider
                  :id :fake
                  :fixture (progn
                             (provider-complete
                              recorder
                              (make-completion-request
                               :model "m"
                               :messages (list (make-user-message "hi"))))
                             (recording-provider-fixture recorder))))
         (response (provider-complete
                    replay
                    (make-completion-request
                     :model "m"
                     :messages (list (make-user-message "hi")))))
         (blocks (message-content-blocks (completion-response-message response))))
    (is (equal '(:audio :video :document :json :refusal :untrusted-text
                 :tool-result)
               (mapcar #'content-block-kind blocks)))
    (is (string= "hello" (audio-block-transcript (first blocks))))
    (is (= 1 (length (video-block-frames (second blocks)))))
    (is (string= "summary" (document-block-text-extraction (third blocks))))
    (is (equal '(:ok t) (json-block-value (fourth blocks))))
    (is (string= "cannot" (refusal-block-text (fifth blocks))))
    (is (string= "external" (untrusted-text-block-text (sixth blocks))))
    (is (string= "ok" (content-block-text (seventh blocks)))))
  (let ((capability (make-model-capability
                     :model "m"
                     :supports-audio-p t
                     :supports-video-p nil
                     :supports-documents-p t)))
    (is (model-capability-supports-audio-p capability))
    (is (not (model-capability-supports-video-p capability)))
    (is (model-capability-supports-documents-p capability))
    (is (member :audio (model-capability-features capability)))
    (is (not (member :video (model-capability-features capability))))
    (is (member :documents (getf (model-capability-plist capability)
                                 :features)))))

(test m25m-rfc0002-provider-extended-block-payloads-and-fail-closed
  (let* ((document (make-document-block "attachment://doc"
                                        :media-type "application/pdf"
                                        :filename "report.pdf"
                                        :data "JVBERg=="))
         (json (make-json-block '(:ticker "AAPL")))
         (refusal (make-refusal-block "cannot"))
         (untrusted (make-untrusted-text-block "external" :source "web")))
    (with-mock-server (server
                       (lambda (request stream)
                         (declare (ignore request))
                         (mock-write-response
                          stream :status 200
                          :headers '(("Content-Type" . "application/json"))
                          :body "{\"model\":\"deepseek-chat\",\"content\":[{\"type\":\"text\",\"text\":\"ok\"}],\"stop_reason\":\"end_turn\",\"usage\":{\"input_tokens\":1,\"output_tokens\":1}}")))
      (let ((provider (%deepseek-provider :server server)))
        (provider-complete
         provider
         (make-completion-request
          :model "deepseek-chat"
          :messages (list (make-user-message-from-blocks
                           (list document json refusal untrusted)))))
        (let* ((wire (%request-json (first (mock-server-requests server))))
               (user (first (json-array-items (%json-get wire "messages"))))
               (parts (json-array-items (%json-get user "content"))))
          (is (= 4 (length parts)))
          (is (string= "document" (%json-get (first parts) "type")))
          (is (string= "report.pdf" (%json-get (first parts) "title")))
          (is (string= "text" (%json-get (second parts) "type")))
          (is (search "AAPL" (%json-get (second parts) "text")))
          (is (string= "text" (%json-get (third parts) "type")))
          (is (string= "cannot" (%json-get (third parts) "text")))
          (is (string= "text" (%json-get (fourth parts) "type")))
          (is (string= "external" (%json-get (fourth parts) "text"))))
        (let ((audio (make-audio-block "attachment://audio" :format "wav"
                                       :data "UklGRg==")))
          (handler-case
              (progn
                (provider-complete
                 provider
                 (make-completion-request
                  :model "deepseek-chat"
                  :messages (list (make-user-message-from-blocks (list audio)))))
                (fail "Expected unsupported DeepSeek audio block."))
            (provider-invalid-request-error (condition)
              (is (eq :unsupported-content-block (provider-error-code condition)))))))))
  (with-mock-server (server
                     (lambda (request stream)
                       (declare (ignore request))
                       (mock-write-response
                        stream :status 200
                        :headers '(("Content-Type" . "application/json"))
                        :body (%openai-json-response :content "ok" :model "gpt-test"))))
    (let ((provider (%openai-provider :server server))
          (document (make-document-block "attachment://doc"
                                         :media-type "application/pdf"
                                         :filename "report.pdf"
                                         :data "JVBERg=="))
          (audio (make-audio-block "attachment://audio"
                                   :media-type "audio/wav"
                                   :format "wav"
                                   :data "UklGRg=="))
          (json (make-json-block '(:ticker "AAPL")))
          (untrusted (make-untrusted-text-block "external" :source "web")))
      (provider-complete
       provider
       (make-completion-request
        :model "gpt-test"
        :messages (list (make-user-message-from-blocks
                         (list document audio json untrusted)))))
      (let* ((wire (%request-json (first (mock-server-requests server))))
             (user (first (json-array-items (%json-get wire "messages"))))
             (parts (json-array-items (%json-get user "content"))))
        (is (= 4 (length parts)))
        (is (string= "file" (%json-get (first parts) "type")))
        (is (string= "report.pdf" (%json-get (first parts) "file" "filename")))
        (is (string= "input_audio" (%json-get (second parts) "type")))
        (is (string= "wav"
                     (%json-get (second parts) "input_audio" "format")))
        (is (string= "UklGRg=="
                     (%json-get (second parts) "input_audio" "data")))
        (is (string= "text" (%json-get (third parts) "type")))
        (is (search "AAPL" (%json-get (third parts) "text")))
        (is (string= "text" (%json-get (fourth parts) "type")))
        (is (string= "external" (%json-get (fourth parts) "text"))))
      (handler-case
          (progn
            (provider-complete
             provider
             (make-completion-request
              :model "gpt-test"
              :messages
              (list (make-user-message-from-blocks
                     (list (make-video-block
                            (list (make-video-frame
                                   0 (make-image-block "attachment://frame")))))))))
            (fail "Expected unsupported OpenAI video block."))
        (provider-invalid-request-error (condition)
          (is (eq :unsupported-content-block (provider-error-code condition)))))
      (handler-case
          (progn
            (provider-complete
             provider
             (make-completion-request
              :model "gpt-test"
              :messages
              (list (make-user-message-from-blocks
                     (list (make-audio-block "attachment://audio"
                                             :format "wav"))))))
            (fail "Expected OpenAI audio without data to fail."))
        (provider-invalid-request-error (condition)
          (is (eq :unsupported-content-block (provider-error-code condition)))))))
  (with-mock-server (server
                     (lambda (request stream)
                       (declare (ignore request))
                       (mock-write-response
                        stream :status 200
                        :headers '(("Content-Type" . "application/json"))
                        :body "{\"model\":\"gpt-test\",\"choices\":[{\"message\":{\"role\":\"assistant\",\"content\":null,\"refusal\":\"policy refusal\"},\"finish_reason\":\"stop\"}]}")))
    (let* ((provider (%openai-provider :server server))
           (response (provider-complete
                      provider
                      (make-completion-request
                       :model "gpt-test"
                       :messages (list (make-user-message "hi")))))
           (blocks (message-content-blocks
                    (completion-response-message response))))
      (is (= 1 (length blocks)))
      (is (eq :refusal (content-block-kind (first blocks))))
      (is (string= "policy refusal" (refusal-block-text (first blocks)))))))
