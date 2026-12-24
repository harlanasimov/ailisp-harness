(in-package #:ailh-builtins)

;;; Bounded PDF text extraction (basic uncompressed content streams plus optional pdftotext)

(defparameter +web-pdf-extract-timeout+ 30)
(defparameter +web-pdf-default-max-pages+ 20)
(defparameter +web-pdf-max-page-limit+ 100)
(defparameter +web-pdf-max-page-number+ 100000)

(defun %pdf-bytes-to-latin1-string (bytes)
  (map 'string #'code-char bytes))

(defun %pdf-decode-utf16be (bytes)
  (let ((output (make-string-output-stream))
        (length (length bytes))
        (index 0))
    (loop while (< (1+ index) length)
          for high = (+ (ash (aref bytes index) 8) (aref bytes (1+ index)))
          do (cond
               ((and (<= #xD800 high #xDBFF)
                     (< (+ index 3) length))
                (let ((low (+ (ash (aref bytes (+ index 2)) 8)
                              (aref bytes (+ index 3)))))
                  (if (<= #xDC00 low #xDFFF)
                      (progn
                        (write-char (code-char (+ #x10000
                                                 (ash (- high #xD800) 10)
                                                 (- low #xDC00)))
                                    output)
                        (incf index 4))
                      (progn
                        (write-char #\? output)
                        (incf index 2)))))
               ((<= #xD800 high #xDFFF)
                (write-char #\? output)
                (incf index 2))
               (t
                (write-char (code-char high) output)
                (incf index 2))))
    (get-output-stream-string output)))

(defun %pdf-decode-string-bytes (bytes)
  (if (and (>= (length bytes) 2)
           (= (aref bytes 0) #xFE)
           (= (aref bytes 1) #xFF))
      (%pdf-decode-utf16be (subseq bytes 2))
      (%pdf-bytes-to-latin1-string bytes)))

(defun %pdf-parse-literal-string (text start)
  "Parse a PDF literal string starting after `(` at START; return (values text next-index)."
  (let ((index start)
        (depth 1)
        (length (length text))
        (output (make-string-output-stream)))
    (loop
      (when (>= index length)
        (return (values (get-output-stream-string output) index)))
      (let ((character (char text index)))
        (cond
          ((char= character #\\)
           (incf index)
           (if (>= index length)
               (return (values (get-output-stream-string output) index))
               (let ((next (char text index)))
                 (cond
                   ((digit-char-p next)
                    (let ((digits (make-string-output-stream)))
                      (loop repeat 3
                            while (and (< index length)
                                       (digit-char-p (char text index)))
                            do (write-char (char text index) digits)
                               (incf index))
                      (let ((value (parse-integer
                                    (get-output-stream-string digits)
                                    :radix 8)))
                        (write-char (code-char (logand #xFF value)) output))))
                   ((or (char= next #\Newline) (char= next #\Return))
                    (incf index)
                    (when (and (< index length)
                               (char= next #\Return)
                               (char= (char text index) #\Newline))
                      (incf index)))
                   (t
                    (write-char (case next
                                  (#\n #\Newline)
                                  (#\r #\Return)
                                  (#\t #\Tab)
                                  (#\b #\Backspace)
                                  (#\f #\Page)
                                  (otherwise next))
                                output)
                    (incf index))))))
          ((char= character #\()
           (incf depth)
           (write-char character output)
           (incf index))
          ((char= character #\))
           (decf depth)
           (if (zerop depth)
               (return (values (get-output-stream-string output) (1+ index)))
               (progn
                 (write-char character output)
                 (incf index))))
          (t
           (write-char character output)
           (incf index)))))))

(defun %pdf-decode-hex-string (text start)
  "Parse a PDF hex string starting after `<` at START; return (values text next-index)."
  (let ((end (position #\> text :start start)))
    (unless end
      (return-from %pdf-decode-hex-string (values "" (length text))))
    (let* ((digits (remove-if (lambda (character)
                                (member character
                                        '(#\Space #\Tab #\Newline #\Return #\Page)
                                        :test #'char=))
                              (subseq text start end)))
           (length (length digits)))
      (when (oddp length)
        (setf digits (concatenate 'string digits "0")
              length (1+ length)))
      (let ((bytes (make-array (floor length 2)
                               :element-type '(unsigned-byte 8))))
        (loop for index from 0 below length by 2
              for high = (or (digit-char-p (char digits index) 16) 0)
              for low = (or (digit-char-p (char digits (1+ index)) 16) 0)
              for byte-index from 0
              do (setf (aref bytes byte-index) (+ (ash high 4) low)))
        (values (%pdf-decode-string-bytes bytes) (1+ end))))))

(defun %pdf-normalize-extracted-text (text)
  (let ((lines (uiop:split-string text :separator '(#\Newline #\Return)))
        (cleaned '())
        (previous-blank-p nil))
    (dolist (line lines)
      (let ((trimmed (string-trim '(#\Space #\Tab #\Page) line)))
        (if (zerop (length trimmed))
            (unless (or previous-blank-p (null cleaned))
              (push "" cleaned)
              (setf previous-blank-p t))
            (progn
              (push trimmed cleaned)
              (setf previous-blank-p nil)))))
    (string-trim '(#\Newline) (format nil "~{~A~^~%~}" (nreverse cleaned)))))

(defun %pdf-content-stream-text (stream-text)
  "Extract basic text from one decompressed PDF content stream string."
  (let ((output (make-string-output-stream))
        (index 0)
        (length (length stream-text))
        (last-character nil)
        (pending-space nil)
        (array-depth 0)
        (text-seen-p nil))
    (labels ((emit-string (text)
               (when (and pending-space
                          (zerop array-depth)
                          last-character
                          (not (member last-character
                                       '(#\Space #\Newline #\Tab)
                                       :test #'char=)))
                 (write-char #\Space output)
                 (setf last-character #\Space))
               (loop for character across text
                     do (write-char character output)
                        (setf last-character character))
               (when (plusp (length text))
                 (setf text-seen-p t pending-space nil)))
             (emit-newline ()
               (unless (or (null last-character)
                           (char= last-character #\Newline))
                 (write-char #\Newline output)
                 (setf last-character #\Newline))
               (setf pending-space nil)))
      (loop while (< index length)
            for character = (char stream-text index)
            do (cond
                 ((member character '(#\Space #\Tab #\Newline #\Return #\Page)
                          :test #'char=)
                  (incf index))
                 ((char= character #\%)
                  (let ((newline (position #\Newline stream-text :start index)))
                    (setf index (or newline length))))
                 ((char= character #\()
                  (multiple-value-bind (value next)
                      (%pdf-parse-literal-string stream-text (1+ index))
                    (emit-string value)
                    (setf index next)))
                 ((char= character #\<)
                  (if (and (< (1+ index) length)
                           (char= (char stream-text (1+ index)) #\<))
                      (setf index (+ index 2))
                      (multiple-value-bind (value next)
                          (%pdf-decode-hex-string stream-text (1+ index))
                        (emit-string value)
                        (setf index next))))
                 ((char= character #\>)
                  (if (and (< (1+ index) length)
                           (char= (char stream-text (1+ index)) #\>))
                      (setf index (+ index 2))
                      (incf index)))
                 ((char= character #\[)
                  (incf array-depth)
                  (incf index))
                 ((char= character #\])
                  (when (plusp array-depth)
                    (decf array-depth))
                  (incf index))
                 ((member character '(#\( #\) #\/ #\{ #\}) :test #'char=)
                  (incf index))
                 ((char= character #\/)
                  (incf index)
                  (loop while (and (< index length)
                                   (not (member (char stream-text index)
                                                '(#\Space #\Tab #\Newline #\Return #\Page
                                                  #\( #\) #\< #\> #\[ #\] #\/ #\%)
                                                :test #'char=)))
                        do (incf index)))
                 (t
                  (let ((start index))
                    (loop while (and (< index length)
                                     (not (member (char stream-text index)
                                                  '(#\Space #\Tab #\Newline #\Return #\Page
                                                    #\( #\) #\< #\> #\[ #\] #\/ #\%)
                                                  :test #'char=)))
                          do (incf index))
                    (let ((token (subseq stream-text start index)))
                      (cond
                        ((member token '("T*" "Td" "TD" "Tm" "ET") :test #'string=)
                         (emit-newline))
                        ((member token '("Tj" "TJ") :test #'string=)
                         (when text-seen-p
                           (setf pending-space t)))
                        (t nil))))))))
    (let ((text (%pdf-normalize-extracted-text
                 (get-output-stream-string output))))
      (unless (zerop (length text)) text))))

(defun %pdf-stream-filtered-p (text stream-position)
  (let* ((dictionary-start (max 0 (- stream-position 1024)))
         (dictionary (subseq text dictionary-start stream-position)))
    (or (%find-ci "/FlateDecode" dictionary)
        (%find-ci "/LZWDecode" dictionary)
        (%find-ci "/DCTDecode" dictionary)
        (%find-ci "/JPXDecode" dictionary))))

(defun %pdf-document-title (text)
  (let ((title-position (%find-ci "/Title" text)))
    (when title-position
      (let ((open (position #\( text :start title-position)))
        (when (and open (< open (length text)))
          (multiple-value-bind (value next)
              (%pdf-parse-literal-string text (1+ open))
            (declare (ignore next))
            (when (plusp (length value))
              (%html-decode-entities
               (%html-collapse-whitespace value)))))))))

(defun %pdf-token-boundary-p (text position)
  (or (>= position (length text))
      (let ((character (char text position)))
        (or (member character '(#\Space #\Tab #\Newline #\Return #\/ #\> #\<)
                    :test #'char=)
            (not (alphanumericp character))))))

(defun %pdf-parse-unsigned-integer-at (text start)
  (let ((index start)
        (length (length text)))
    (loop while (and (< index length)
                     (member (char text index)
                             '(#\Space #\Tab #\Newline #\Return)
                             :test #'char=))
          do (incf index))
    (let ((digits-start index))
      (loop while (and (< index length)
                       (digit-char-p (char text index)))
            do (incf index))
      (when (> index digits-start)
        (handler-case
            (parse-integer (subseq text digits-start index))
          (error () nil))))))

(defun %pdf-document-page-count (text)
  "Best-effort total page count from a PDF page tree or page objects."
  (let ((position 0)
        (length (length text))
        (tree-count nil)
        (page-objects 0))
    (loop
      (let ((type-position (%find-ci "/Type" text :start position)))
        (when (null type-position)
          (return))
        (let ((after-type (+ type-position 5)))
          (when (< after-type length)
            (let ((pages-position (%find-ci "/Pages" text :start after-type)))
              (when (and pages-position
                         (<= pages-position (+ after-type 16))
                         (%pdf-token-boundary-p text (+ pages-position 6)))
                (let ((dict-end (search ">>" text :start2 (+ pages-position 6))))
                  (let ((count-position
                          (and dict-end
                               (%find-ci "/Count" text :start (+ pages-position 6)))))
                    (when (and count-position (< count-position dict-end))
                      (let ((value (%pdf-parse-unsigned-integer-at
                                    text (+ count-position 6))))
                        (when (and value (plusp value))
                          (setf tree-count
                                (if tree-count
                                    (max tree-count value)
                                    value)))))))))
            (let ((page-position (%find-ci "/Page" text :start after-type)))
              (when (and page-position
                         (<= page-position (+ after-type 16))
                         (%pdf-token-boundary-p text (+ page-position 5)))
                (incf page-objects)))))
        (setf position (+ type-position 5))))
    (or tree-count
        (when (plusp page-objects)
          page-objects))))

(defun %pdf-find-pdfinfo ()
  (flet ((available (path)
           (and (stringp path)
                (plusp (length path))
                (probe-file path)
                (namestring path))))
    (let ((configured (ailh-platform:environment-variable "AILISP_HARNESS_PDFINFO")))
      (or (available configured)
          (loop for directory in (uiop:split-string
                                  (or (ailh-platform:environment-variable "PATH") "")
                                  :separator '(#\:))
                for candidate = (and (plusp (length directory))
                                     (merge-pathnames
                                      "pdfinfo"
                                      (uiop:ensure-directory-pathname directory)))
                for found = (and candidate (available candidate))
                when found return found)
          (loop for path in '("/opt/homebrew/bin/pdfinfo"
                              "/usr/local/bin/pdfinfo"
                              "/usr/bin/pdfinfo")
                for found = (available path)
                when found return found)))))

(defun %pdf-parse-pdfinfo-pages (text)
  (dolist (line (uiop:split-string text :separator '(#\Newline #\Return)))
    (let ((trimmed (string-trim '(#\Space #\Tab) line)))
      (when (and (>= (length trimmed) 6)
                 (string-equal "Pages:" (subseq trimmed 0 6)))
        (let ((value (handler-case
                         (parse-integer (string-trim '(#\Space #\Tab)
                                                     (subseq trimmed 6))
                                        :junk-allowed t)
                       (error () nil))))
          (when (and value (plusp value))
            (return-from %pdf-parse-pdfinfo-pages value))))))
  nil)

(defun %pdf-pdfinfo-page-count (bytes execution-context timeout max-bytes)
  (let ((executable (%pdf-find-pdfinfo)))
    (unless executable
      (return-from %pdf-pdfinfo-page-count nil))
    (let* ((directory (%web-make-private-temp-directory))
           (input (merge-pathnames "input.pdf" directory))
           (output (merge-pathnames "info.txt" directory))
           (stderr (merge-pathnames "stderr.txt" directory))
           (process nil))
      (unwind-protect
           (handler-case
               (progn
                 (%web-write-file-bytes input bytes)
                 (setf process
                       (ailh-platform:run-host-program
                        executable
                        (list (namestring input))
                        :wait nil :search nil
                        :output (namestring output)
                        :error (namestring stderr)
                        :directory (namestring directory)))
                 (let ((exit-code
                         (%web-wait-process
                          process
                          :timeout timeout
                          :cancellation-token
                          (when execution-context
                            (tool-execution-context-cancellation-token execution-context)))))
                   (when (and (integerp exit-code) (zerop exit-code))
                     (%pdf-parse-pdfinfo-pages
                      (nth-value 0 (%web-read-file-text output max-bytes))))))
             (tool-execution-cancelled (condition)
               (error condition))
             (error () nil))
        (when process
          (handler-case (ailh-platform:host-process-close process)
            (error () nil)))
        (%web-delete-directory-quietly directory)))))

(defun %pdf-extract-uncompressed-text (bytes)
  "Extract text from uncompressed PDF content streams. Return plist or NIL."
  (let* ((text (%pdf-bytes-to-latin1-string bytes))
         (length (length text))
         (position 0)
         (parts '())
         (title (%pdf-document-title text)))
    (when (null (%find-ci "%PDF-" text))
      (return-from %pdf-extract-uncompressed-text nil))
    (loop
      (let ((stream-position (%find-ci "stream" text :start position)))
        (when (null stream-position)
          (return))
        (let ((after (+ stream-position 6)))
          (if (or (>= after length)
                  (not (member (char text after)
                               '(#\Newline #\Return #\Space #\Tab #\Page)
                               :test #'char=)))
              (setf position after)
              (progn
                (unless (%pdf-stream-filtered-p text stream-position)
                  (let ((stream-start after))
                    (when (< stream-start length)
                      (when (char= (char text stream-start) #\Return)
                        (incf stream-start))
                      (when (and (< stream-start length)
                                 (char= (char text stream-start) #\Newline))
                        (incf stream-start)))
                    (let ((stream-end (%find-ci "endstream" text :start stream-start)))
                      (if stream-end
                          (let* ((stream-text (subseq text stream-start stream-end))
                                 (extracted (%pdf-content-stream-text stream-text)))
                            (when extracted
                              (push extracted parts)
                              (setf position (+ stream-end 9))))
                          (setf position length)))))
                (when (<= position stream-position)
                  (setf position after)))))))
    (let ((pages (nreverse parts)))
      (when pages
        (list :pages pages
              :text (%pdf-normalize-extracted-text
                     (format nil "~{~A~%~%~}" pages))
              :title (or title ""))))))

(defun %pdf-find-pdftotext ()
  (flet ((available (path)
           (and (stringp path)
                (plusp (length path))
                (probe-file path)
                (namestring path))))
    (let ((configured (ailh-platform:environment-variable "AILISP_HARNESS_PDFTOTEXT")))
      (or (available configured)
          (loop for directory in (uiop:split-string
                                  (or (ailh-platform:environment-variable "PATH") "")
                                  :separator '(#\:))
                for candidate = (and (plusp (length directory))
                                     (merge-pathnames
                                      "pdftotext"
                                      (uiop:ensure-directory-pathname directory)))
                for found = (and candidate (available candidate))
                when found return found)
          (loop for path in '("/opt/homebrew/bin/pdftotext"
                              "/usr/local/bin/pdftotext"
                              "/usr/bin/pdftotext")
                for found = (available path)
                when found return found)))))

(defun %pdf-run-pdftotext (bytes execution-context timeout max-bytes
                           &key start-page end-page)
  (let ((executable (%pdf-find-pdftotext)))
    (unless executable
      (return-from %pdf-run-pdftotext (values nil nil nil)))
    (let* ((directory (%web-make-private-temp-directory))
           (input (merge-pathnames "input.pdf" directory))
           (output (merge-pathnames "output.txt" directory))
           (stdout (merge-pathnames "stdout.txt" directory))
           (stderr (merge-pathnames "stderr.txt" directory))
           (arguments (append (list "-layout" "-q" "-enc" "UTF-8")
                              (when start-page
                                (list "-f" (format nil "~D" start-page)))
                              (when end-page
                                (list "-l" (format nil "~D" end-page)))
                              (list (namestring input) (namestring output))))
           (process nil))
      (unwind-protect
           (progn
             (%web-write-file-bytes input bytes)
             (setf process
                   (ailh-platform:run-host-program
                    executable arguments
                    :wait nil :search nil
                    :output (namestring stdout)
                    :error (namestring stderr)
                    :directory (namestring directory)))
             (let ((exit-code
                     (%web-wait-process
                      process
                      :timeout timeout
                      :cancellation-token
                      (when execution-context
                        (tool-execution-context-cancellation-token execution-context)))))
               (if (and (integerp exit-code) (zerop exit-code))
                   (multiple-value-bind (text truncated-p)
                       (%web-read-file-text output max-bytes)
                     (values text truncated-p nil))
                   (multiple-value-bind (error-text error-truncated)
                       (%web-read-file-text stderr 2048)
                     (declare (ignore error-truncated))
                     (values nil nil (or error-text "pdftotext failed."))))))
        (when process
          (handler-case (ailh-platform:host-process-close process)
            (error () nil)))
        (%web-delete-directory-quietly directory)))))

(defun %pdf-parse-page-number (text)
  (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
    (when (zerop (length trimmed))
      (%builtin-error "Invalid PDF page selector: empty page number."))
    (handler-case
        (let ((value (parse-integer trimmed :junk-allowed nil)))
          (when (or (<= value 0) (> value +web-pdf-max-page-number+))
            (%builtin-error "PDF page number must be between 1 and ~D, got ~D."
                            +web-pdf-max-page-number+ value))
          value)
      (builtin-tool-error (condition) (error condition))
      (error ()
        (%builtin-error "Invalid PDF page selector number: ~A" trimmed)))))

(defun %pdf-parse-page-selection (spec max-pages)
  (cond
    ((null spec) nil)
    ((not (stringp spec))
     (%builtin-error "PDF page selector must be a string such as \"1-5,8\"."))
    ((zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) spec)))
     nil)
    (t
     (let ((pages '()))
       (dolist (part (uiop:split-string spec :separator '(#\,)))
         (let* ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) part))
                (dash (position #\- trimmed)))
           (cond
             ((null dash)
              (push (%pdf-parse-page-number trimmed) pages))
             (t
              (let ((start (%pdf-parse-page-number (subseq trimmed 0 dash)))
                    (end (%pdf-parse-page-number (subseq trimmed (1+ dash)))))
                (when (> start end)
                  (%builtin-error "Invalid PDF page range ~A: start exceeds end."
                                  trimmed))
                (when (> (1+ (- end start)) max-pages)
                  (%builtin-error
                   "PDF page range ~A requests ~D pages, exceeding :MAX-PDF-PAGES (~D)."
                   trimmed (1+ (- end start)) max-pages))
                (loop for page from start to end
                      do (push page pages)))))))
       (let ((unique (sort (remove-duplicates pages) #'<)))
         (when (> (length unique) max-pages)
           (%builtin-error
            "PDF page selection requests ~D pages, exceeding :MAX-PDF-PAGES (~D)."
            (length unique) max-pages))
         unique)))))

(defun %pdf-contiguous-page-ranges (pages)
  (let ((ranges '()))
    (dolist (page (sort (remove-duplicates (copy-list pages) :test #'=) #'<))
      (if (and ranges (= page (1+ (cdar ranges))))
          (setf (cdar ranges) page)
          (push (cons page page) ranges)))
    (nreverse ranges)))

(defun %pdf-format-page-ranges (pages)
  (let ((ranges (%pdf-contiguous-page-ranges pages)))
    (format nil "~{~A~^,~}"
            (mapcar (lambda (range)
                      (if (= (car range) (cdr range))
                          (format nil "~D" (car range))
                          (format nil "~D-~D" (car range) (cdr range))))
                    ranges))))

(defun %pdf-split-extracted-pages (text start-page)
  (let* ((chunks (uiop:split-string text :separator '(#\Page)))
         (chunks (if (and (> (length chunks) 1)
                          (string= (car (last chunks)) ""))
                     (butlast chunks)
                     chunks)))
    (loop for chunk in chunks
          for page from start-page
          collect (cons page
                        (string-trim '(#\Space #\Tab #\Newline #\Return #\Page)
                                     chunk)))))

(defun %pdf-format-extracted-pages (page-texts)
  (with-output-to-string (output)
    (dolist (entry page-texts)
      (format output "[page ~D]~%" (car entry))
      (write-string (string-trim '(#\Space #\Tab #\Newline #\Return #\Page)
                                 (cdr entry))
                    output)
      (terpri output)
      (terpri output))))

(defun %pdf-finalize-extraction (page-texts title extractor max-bytes
                                 page-truncated-p missing-pages total-pages)
  (let* ((formatted (%pdf-format-extracted-pages page-texts))
         (truncated-p (> (%utf8-octet-length formatted) max-bytes))
         (page-count (length page-texts)))
    (list :text (if truncated-p
                    (nth-value 0 (%truncate-utf8 formatted max-bytes))
                    formatted)
          :title (or title "")
          :extractor extractor
          :pages (mapcar #'car page-texts)
          :page-truncated-p (and page-truncated-p t)
          :missing-pages missing-pages
          :total-pages total-pages
          :unread-pages (when total-pages
                          (max 0 (- total-pages page-count)))
          :truncated-p truncated-p)))

(defun %pdf-select-builtin-pages (pages requested max-pages)
  (let* ((total (length pages))
         (wanted (or requested
                     (loop for page from 1 to (min total max-pages)
                           collect page)))
         (found '())
         (missing '()))
    (dolist (page wanted)
      (if (and (>= page 1) (<= page total))
          (push (cons page (nth (1- page) pages)) found)
          (push page missing)))
    (values (sort (nreverse found) #'< :key #'car)
            (and (null requested) (> total max-pages))
            (sort missing #'<))))

(defun %pdf-pdftotext-extraction (bytes execution-context timeout max-bytes
                                  requested max-pages title total-pages)
  (unless (%pdf-find-pdftotext)
    (return-from %pdf-pdftotext-extraction nil))
  (let* ((start-time (ailh-platform:platform-now))
         (ranges (if requested
                     (%pdf-contiguous-page-ranges requested)
                     (list (cons 1 max-pages))))
         (page-texts '())
         (truncated-p nil)
         (error-message nil))
    (dolist (range ranges)
      (let ((remaining (- timeout
                          (- (ailh-platform:platform-now) start-time))))
        (when (<= remaining 0)
          (setf error-message "pdftotext extraction timed out.")
          (return))
        (multiple-value-bind (text range-truncated range-error)
            (%pdf-run-pdftotext bytes execution-context remaining max-bytes
                                :start-page (car range)
                                :end-page (cdr range))
          (cond
            (range-error
             (setf error-message range-error)
             (return))
            ((null text)
             (setf error-message "pdftotext produced no output.")
             (return))
            (t
             (setf truncated-p (or truncated-p range-truncated))
             (dolist (entry (%pdf-split-extracted-pages text (car range)))
               (when (and (>= (car entry) (car range))
                          (<= (car entry) (cdr range)))
                 (push entry page-texts))))))))
    (cond
      (error-message
       (list :text nil :title (or title "") :extractor nil :pages nil
             :total-pages total-pages :unread-pages nil
             :error (format nil "PDF text extraction failed: ~A"
                            (string-trim '(#\Space #\Tab #\Newline #\Return)
                                         error-message))))
      ((null page-texts)
       (list :text nil :title (or title "") :extractor nil :pages nil
             :total-pages total-pages :unread-pages nil
             :error "PDF text extraction failed: pdftotext produced no pages."))
      (t
       (let* ((ordered (sort (remove-duplicates page-texts
                                                :key #'car :test #'=)
                             #'< :key #'car))
              (found-pages (mapcar #'car ordered))
              (missing (if requested
                           (sort (loop for page in requested
                                       unless (member page found-pages :test #'=)
                                         collect page)
                                 #'<)
                           nil))
              (page-truncated-p (and (null requested)
                                     (>= (length ordered) max-pages))))
         (let* ((effective-total
                  (or total-pages
                      (and (null requested)
                           (not page-truncated-p)
                           (length ordered))))
                (result (%pdf-finalize-extraction
                         ordered title :pdftotext max-bytes
                         page-truncated-p missing effective-total)))
           (when truncated-p
             (setf (getf result :truncated-p) t))
           result))))))

(defun %pdf-extract-document (bytes execution-context max-bytes
                              &key page-spec max-pages)
  "Return plist with :text, :title, :extractor, :pages, totals, truncation, and :error."
  (let* ((effective-max-pages (or max-pages +web-pdf-default-max-pages+))
         (requested (%pdf-parse-page-selection page-spec effective-max-pages))
         (pdf-text (%pdf-bytes-to-latin1-string bytes))
         (title (%pdf-document-title pdf-text))
         (parsed-total (%pdf-document-page-count pdf-text))
         (basic (%pdf-extract-uncompressed-text bytes)))
    (if (and basic (getf basic :pages))
        (let ((total-pages (or parsed-total (length (getf basic :pages)))))
          (multiple-value-bind (page-texts page-truncated-p missing)
              (%pdf-select-builtin-pages (getf basic :pages)
                                         requested effective-max-pages)
            (if page-texts
                (%pdf-finalize-extraction
                 page-texts (or (getf basic :title) title) :builtin max-bytes
                 page-truncated-p missing total-pages)
                (list :text nil :title (or (getf basic :title) title)
                      :extractor nil :pages nil :missing-pages missing
                      :total-pages total-pages :unread-pages nil
                      :error (format nil "Requested PDF pages were not found: ~A."
                                     (%pdf-format-page-ranges missing))))))
        (let ((total-pages (or parsed-total
                               (%pdf-pdfinfo-page-count
                                bytes execution-context 10 65536))))
          (or (%pdf-pdftotext-extraction bytes execution-context
                                         +web-pdf-extract-timeout+ max-bytes
                                         requested effective-max-pages title
                                         total-pages)
              (list :text nil :title (or title "") :extractor nil :pages nil
                    :total-pages total-pages :unread-pages nil
                    :error "PDF text extraction failed or PDF is encrypted/scanned; original response preserved in artifact."))))))
