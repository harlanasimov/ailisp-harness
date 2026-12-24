(in-package #:ailh-builtins)

;;; Web response text extraction helpers, process bounds, and HTML extraction

(defparameter +web-max-extracted-bytes+ 4194304)

(defgeneric web-transport-fetch-bytes (transport request)
  (:documentation "Fetch REQUEST and return a WEB-RESPONSE whose body is available as octets."))

(defun %web-split-lines (text)
  (let ((lines '())
        (start 0)
        (length (length text)))
    (loop for index from 0 below length
          when (char= (char text index) #\Newline)
            do (push (string-right-trim '(#\Return) (subseq text start index)) lines)
               (setf start (1+ index)))
    (push (string-right-trim '(#\Return) (subseq text start length)) lines)
    (nreverse lines)))

(defun %web-decode-utf8-bytes (bytes)
  "Decode BYTES as UTF-8, falling back to a byte-to-character mapping."
  (handler-case
      (ailh-platform:utf8-octets-to-string bytes)
    (error ()
      (map 'string #'code-char bytes))))

(defun %web-string-starts-with-ci-p (string position prefix)
  (let ((end (+ position (length prefix))))
    (and (<= end (length string))
         (string-equal string prefix :start1 position :end1 end))))

(defun %find-ci (needle haystack &key (start 0))
  (when (and (stringp needle) (stringp haystack) (plusp (length needle)))
    (let ((limit (- (length haystack) (length needle))))
      (loop for index from (max 0 start) to limit
            when (string-equal haystack needle
                               :start1 index :end1 (+ index (length needle)))
              return index))))

;;; HTML entity decoding

(defparameter +html-named-entities+
  '(("amp" . "&")
    ("lt" . "<")
    ("gt" . ">")
    ("quot" . "\"")
    ("apos" . "'")
    ("nbsp" . " ")
    ("ndash" . "–")
    ("mdash" . "—")
    ("hellip" . "…")
    ("lsquo" . "‘")
    ("rsquo" . "’")
    ("ldquo" . "“")
    ("rdquo" . "”")
    ("copy" . "©")
    ("reg" . "®")
    ("trade" . "™")
    ("bull" . "•")
    ("middot" . "·")
    ("laquo" . "«")
    ("raquo" . "»")
    ("euro" . "€")
    ("pound" . "£")
    ("yen" . "¥")))

(defun %html-decode-entity (entity)
  (cond
    ((and (plusp (length entity)) (char= (char entity 0) #\#))
     (let* ((hex-p (and (> (length entity) 1)
                        (member (char entity 1) '(#\x #\X) :test #'char=)))
            (digits (if hex-p (subseq entity 2) (subseq entity 1)))
            (number (handler-case
                        (parse-integer digits :radix (if hex-p 16 10))
                      (error () nil))))
       (when (and (integerp number)
                  (<= 0 number #x10FFFF)
                  (not (<= #xD800 number #xDFFF)))
         (string (code-char number)))))
    (t
     (cdr (assoc (string-downcase entity) +html-named-entities+ :test #'string=)))))

(defun %html-decode-entities (text)
  (let ((length (length text)))
    (with-output-to-string (output)
      (let ((index 0))
        (loop while (< index length)
              for character = (char text index)
              do (if (char= character #\&)
                     (let ((semicolon (position #\; text
                                                :start (1+ index)
                                                :end (min length (+ index 14)))))
                       (if semicolon
                           (let* ((entity (subseq text (1+ index) semicolon))
                                  (decoded (%html-decode-entity entity)))
                             (if decoded
                                 (progn
                                   (write-string decoded output)
                                   (setf index (1+ semicolon)))
                                 (progn
                                   (write-char character output)
                                   (incf index))))
                           (progn
                             (write-char character output)
                             (incf index))))
                     (progn
                       (write-char character output)
                       (incf index))))))))

(defun %html-collapse-whitespace (text)
  (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return #\Page)
                              text)))
    (with-output-to-string (output)
      (let ((pending-space nil))
        (loop for character across trimmed
              do (if (member character
                             '(#\Space #\Tab #\Newline #\Return #\Page)
                             :test #'char=)
                     (setf pending-space t)
                     (progn
                       (when pending-space
                         (write-char #\Space output)
                         (setf pending-space nil))
                       (write-char character output))))))))

;;; Minimal tolerant HTML scanning

(defun %html-prefix-p (html position prefix)
  (let ((end (+ position (length prefix))))
    (and (<= end (length html))
         (string= html prefix :start1 position :end1 end))))

(defun %html-tag-end (html start)
  "Return the position after the closing `>` of the tag starting at START."
  (let ((index (1+ start))
        (length (length html))
        (quote nil))
    (loop while (< index length)
          for character = (char html index)
          do (cond
               (quote
                (when (char= character quote)
                  (setf quote nil)))
               ((or (char= character #\") (char= character #\'))
                (setf quote character))
               ((char= character #\>)
                (return (1+ index))))
             (incf index))))

(defun %html-parse-attributes (html start end)
  (let ((attributes '())
        (index start))
    (labels ((skip-space ()
               (loop while (and (< index end)
                                (member (char html index)
                                        '(#\Space #\Tab #\Newline #\Return #\Page)
                                        :test #'char=))
                     do (incf index)))
             (name-character-p (character)
               (or (alphanumericp character)
                   (member character '(#\- #\_ #\: #\.) :test #'char=))))
      (loop
        (skip-space)
        (when (>= index end)
          (return (nreverse attributes)))
        (when (char= (char html index) #\/)
          (incf index)
          (return (nreverse attributes)))
        (let ((name-start index))
          (loop while (and (< index end)
                           (name-character-p (char html index)))
                do (incf index))
          (when (= name-start index)
            (incf index)
            (return (nreverse attributes)))
          (let ((name (string-downcase (subseq html name-start index)))
                (value ""))
            (skip-space)
            (when (and (< index end) (char= (char html index) #\=))
              (incf index)
              (skip-space)
              (if (and (< index end)
                       (member (char html index) '(#\" #\') :test #'char=))
                  (let* ((quote (char html index))
                         (value-start (1+ index))
                         (value-end (or (position quote html :start value-start :end end)
                                        end)))
                    (setf value (subseq html value-start value-end)
                          index (min end (1+ value-end))))
                  (let ((value-start index))
                    (loop while (and (< index end)
                                     (not (member (char html index)
                                                  '(#\Space #\Tab #\Newline #\Return #\Page)
                                                  :test #'char=)))
                          do (incf index))
                    (setf value (subseq html value-start index)))))
            (push (cons name (%html-decode-entities value)) attributes)))))))

(defun %html-parse-tag (html start end)
  "Parse tag HTML[START,END) and return (values closing-p self-closing-p name attrs)."
  (let ((index (1+ start))
        (limit (max start (- end 1))))
    (loop while (and (< index limit)
                     (member (char html index)
                             '(#\Space #\Tab #\Newline #\Return #\Page)
                             :test #'char=))
          do (incf index))
    (let ((closing-p (and (< index limit) (char= (char html index) #\/))))
      (when closing-p (incf index))
      (loop while (and (< index limit)
                       (member (char html index)
                               '(#\Space #\Tab #\Newline #\Return #\Page)
                               :test #'char=))
            do (incf index))
      (let ((name-start index))
        (loop while (and (< index limit)
                         (or (alphanumericp (char html index))
                             (member (char html index) '(#\- #\_ #\:) :test #'char=)))
              do (incf index))
        (let* ((name (string-downcase (subseq html name-start index)))
               (self-closing-p
                 (and (>= limit (1+ index))
                      (char= (char html (max start (1- limit))) #\/)))
               (attrs (if closing-p
                          '()
                          (%html-parse-attributes html index (max index (1- end))))))
          (values closing-p self-closing-p name attrs))))))

(defun %html-attribute (attributes name)
  (cdr (assoc (string-downcase name) attributes :test #'string=)))

(defun %html-find-element-range (html tag)
  "Return (START . END) content range of the first non-nested TAG, or NIL."
  (let* ((tag-lower (string-downcase tag))
         (needle (concatenate 'string "<" tag-lower))
         (search-start 0)
         (length (length html)))
    (loop
      (let ((open (%find-ci needle html :start search-start)))
        (when (null open)
          (return nil))
        (let* ((after-name (+ open 1 (length tag-lower)))
               (next (and (< after-name length) (char html after-name))))
          (if (and next
                   (not (member next
                                '(#\Space #\Tab #\Newline #\Return #\Page #\/ #\>)
                                :test #'char=)))
              (setf search-start after-name)
              (let ((tag-end (%html-tag-end html open)))
                (when (null tag-end)
                  (return nil))
                (let ((inner-start tag-end)
                      (position tag-end)
                      (depth 1))
                  (loop while (< position length)
                        do (let ((lt (position #\< html :start position)))
                             (when (null lt) (return nil))
                             (cond
                               ((%html-prefix-p html lt "<!--")
                                (let ((close (search "-->" html :start2 (+ lt 4))))
                                  (setf position (if close (+ close 3) length))))
                               ((or (%html-prefix-p html lt "<!")
                                    (%html-prefix-p html lt "<?"))
                                (let ((close (position #\> html :start (1+ lt))))
                                  (setf position (if close (1+ close) length))))
                               (t
                                (let ((end (%html-tag-end html lt)))
                                  (when (null end)
                                    (return nil))
                                  (multiple-value-bind (closing self name)
                                      (%html-parse-tag html lt end)
                                    (when (and name (string= name tag-lower))
                                      (cond
                                        (closing
                                         (decf depth)
                                         (when (zerop depth)
                                           (return-from %html-find-element-range
                                             (cons inner-start lt))))
                                        (self nil)
                                        (t (incf depth)))))
                                  (setf position end)))))))
                  (setf search-start (max (1+ open) tag-end)))))))))

(defun %html-strip-tags-to-text (html)
  (let ((length (length html))
        (position 0))
    (with-output-to-string (output)
      (loop while (< position length)
            do (let ((lt (position #\< html :start position)))
                 (let ((text-end (or lt length)))
                   (when (> text-end position)
                     (write-string (%html-decode-entities
                                    (subseq html position text-end))
                                   output))
                   (when (null lt)
                     (return))
                   (if (or (%html-prefix-p html lt "<!--")
                           (%html-prefix-p html lt "<!")
                           (%html-prefix-p html lt "<?"))
                       (let ((close (position #\> html :start (1+ lt))))
                         (setf position (if close (1+ close) length)))
                       (let ((end (%html-tag-end html lt)))
                         (if (null end)
                             (setf position length)
                             (progn
                               (multiple-value-bind (closing self name)
                                   (%html-parse-tag html lt end)
                                 (declare (ignore closing self))
                                 (if (member name '("script" "style" "noscript" "template")
                                             :test #'string=)
                                     (let ((close (%find-ci
                                                   (concatenate 'string "</" name)
                                                   html :start end)))
                                       (if close
                                           (let ((close-end (%html-tag-end html close)))
                                             (setf position (or close-end length)))
                                           (setf position length)))
                                     (setf position end)))))))))
             finally (return (%html-collapse-whitespace
                              (get-output-stream-string output)))))))

(defun %json-string-field (text key)
  (let* ((needle (format nil "\"~A\"" key))
         (found (%find-ci needle text)))
    (when found
      (let ((colon (position #\: text :start (+ found (length needle)))))
        (when colon
          (let ((index (1+ colon)))
            (loop while (and (< index (length text))
                             (member (char text index)
                                     '(#\Space #\Tab #\Newline #\Return)
                                     :test #'char=))
                  do (incf index))
            (when (and (< index (length text))
                       (char= (char text index) #\"))
              (let ((value (make-string-output-stream))
                    (escaped nil)
                    (cursor (1+ index)))
                (loop while (< cursor (length text))
                      for character = (char text cursor)
                      do (cond
                           (escaped
                            (write-char character value)
                            (setf escaped nil))
                           ((char= character #\\)
                            (setf escaped t))
                           ((char= character #\")
                            (return (%html-decode-entities
                                     (get-output-stream-string value))))
                           (t (write-char character value)))
                         (incf cursor))
                nil))))))))

(defun %html-extract-metadata (html)
  (let ((title nil) (og-title nil) (h1 nil) (published nil)
        (length (length html))
        (position 0))
    (loop while (< position length)
          do (let ((lt (position #\< html :start position)))
               (when (null lt)
                 (return))
               (cond
                 ((%html-prefix-p html lt "<!--")
                  (let ((close (search "-->" html :start2 (+ lt 4))))
                    (setf position (if close (+ close 3) length))))
                 ((or (%html-prefix-p html lt "<!")
                      (%html-prefix-p html lt "<?"))
                  (let ((close (position #\> html :start (1+ lt))))
                    (setf position (if close (1+ close) length))))
                 (t
                  (let ((end (%html-tag-end html lt)))
                    (if (null end)
                        (setf position length)
                        (multiple-value-bind (closing self name attrs)
                            (%html-parse-tag html lt end)
                          (declare (ignore self))
                          (cond
                            ((and (not closing) (string= name "title"))
                             (let ((close (%find-ci "</title" html :start end)))
                               (when close
                                 (let ((text (%html-strip-tags-to-text
                                              (subseq html end close))))
                                   (unless (zerop (length text))
                                     (setf title text))))
                               (setf position
                                     (if close
                                         (or (%html-tag-end html close) length)
                                         end))))
                            ((and (not closing) (string= name "meta"))
                             (let* ((key (string-downcase
                                          (or (%html-attribute attrs "property")
                                              (%html-attribute attrs "name")
                                              "")))
                                    (content (%html-attribute attrs "content")))
                               (when (and content (plusp (length content)))
                                 (cond
                                   ((member key '("og:title" "twitter:title")
                                            :test #'string=)
                                    (unless og-title
                                      (setf og-title content)))
                                   ((member key '("article:published_time"
                                                  "datepublished" "date"
                                                  "pubdate" "publish-date"
                                                  "publish_date" "dc.date")
                                            :test #'string=)
                                    (unless published
                                      (setf published content))))))
                             (setf position end))
                            ((and (not closing) (string= name "time"))
                             (let ((datetime (%html-attribute attrs "datetime")))
                               (when (and datetime
                                          (plusp (length datetime))
                                          (null published))
                                 (setf published datetime)))
                             (setf position end))
                            ((and (not closing) (string= name "script"))
                             (let* ((type (string-downcase
                                           (or (%html-attribute attrs "type") "")))
                                    (close (%find-ci "</script" html :start end))
                                    (close-end (and close (%html-tag-end html close))))
                               (when (and (string= type "application/ld+json") close)
                                 (let ((text (subseq html end close)))
                                   (unless published
                                     (let ((value (%json-string-field text "datePublished")))
                                       (when value
                                         (setf published value))))
                                   (unless og-title
                                     (let ((value (%json-string-field text "headline")))
                                       (when value
                                         (setf og-title value))))))
                               (setf position (or close-end length))))
                            ((and (not closing) (string= name "h1"))
                             (let ((range (%html-find-element-range html "h1")))
                               (when range
                                 (let ((text (%html-strip-tags-to-text
                                              (subseq html (car range) (cdr range)))))
                                   (unless (zerop (length text))
                                     (unless h1
                                       (setf h1 text))))))
                             (setf position end))
                            (t
                             (setf position end))))))))))
    (list :title (or og-title title h1 "")
          :published-at (or published ""))))

(defun %html-to-markdown (html)
  (let ((buffer (make-array 0 :element-type 'character
                            :adjustable t :fill-pointer 0))
        (stack '())
        (pre-depth 0))
    (labels ((last-character ()
               (when (plusp (fill-pointer buffer))
                 (aref buffer (1- (fill-pointer buffer)))))
             (append-string (text)
               (loop for character across text
                     do (vector-push-extend character buffer)))
             (append-newline ()
               (append-string (string #\Newline)))
             (append-block ()
               (let ((newlines 0)
                     (index (1- (fill-pointer buffer))))
                 (loop while (and (>= index 0)
                                  (char= (aref buffer index) #\Newline))
                       do (incf newlines)
                          (decf index))
                 (when (plusp (fill-pointer buffer))
                   (when (< newlines 2)
                     (loop repeat (- 2 newlines) do (append-newline))))))
             (emit-text (text)
               (if (plusp pre-depth)
                   (let ((normalized (substitute #\Newline #\Return text)))
                     (append-string normalized))
                   (let ((pending-space nil))
                     (loop for character across text
                           do (if (member character
                                          '(#\Space #\Tab #\Newline #\Return #\Page)
                                          :test #'char=)
                                  (setf pending-space t)
                                  (progn
                                    (when pending-space
                                      (let ((last (last-character)))
                                        (when (and last
                                                   (not (char= last #\Space))
                                                   (not (char= last #\Newline)))
                                          (vector-push-extend #\Space buffer)))
                                      (setf pending-space nil))
                                    (vector-push-extend character buffer))))
                     (when (and pending-space
                                (last-character)
                                (not (char= (last-character) #\Space))
                                (not (char= (last-character) #\Newline)))
                       (vector-push-extend #\Space buffer)))))
             (void-tag-p (name)
               (member name
                       '("area" "base" "br" "col" "embed" "hr" "img" "input"
                         "link" "meta" "param" "source" "track" "wbr")
                       :test #'string=))
             (skip-tag-p (name)
               (member name
                       '("script" "style" "noscript" "template" "svg" "nav"
                         "footer" "aside" "form" "button" "select" "iframe"
                         "dialog" "canvas" "head")
                       :test #'string=))
             (suppressed-p ()
               (some (lambda (entry) (getf entry :suppressed)) stack))
             (emit-open (name attrs)
               (cond
                 ((member name '("h1" "h2" "h3" "h4" "h5" "h6") :test #'string=)
                  (append-block)
                  (append-string (make-string (digit-char-p (char name 1))
                                              :initial-element #\#))
                  (append-string " "))
                 ((string= name "p")
                  (append-block))
                 ((member name '("div" "section" "article" "main" "header" "blockquote"
                                 "table" "tr" "ul" "ol")
                          :test #'string=)
                  (append-block))
                 ((string= name "li")
                  (append-block)
                  (append-string "- "))
                 ((string= name "br")
                  (append-newline))
                 ((string= name "hr")
                  (append-block)
                  (append-string "---")
                  (append-block))
                 ((string= name "pre")
                  (append-block)
                  (append-string "```")
                  (append-newline))
                 ((string= name "code")
                  (unless (plusp pre-depth)
                    (append-string "`")))
                 ((member name '("strong" "b") :test #'string=)
                  (append-string "**"))
                 ((member name '("em" "i") :test #'string=)
                  (append-string "*"))
                 ((string= name "a")
                  (let ((href (%html-attribute attrs "href")))
                    (when (and href
                               (or (uiop:string-prefix-p "http://" (string-downcase href))
                                   (uiop:string-prefix-p "https://" (string-downcase href))
                                   (uiop:string-prefix-p "/" href)
                                   (uiop:string-prefix-p "#" href)))
                      (append-string "[")
                      (setf (getf (car stack) :href) href))))))
             (emit-close (entry)
               (let ((name (getf entry :name))
                     (suppressed (getf entry :suppressed))
                     (href (getf entry :href)))
                 (unless suppressed
                   (cond
                     ((member name '("h1" "h2" "h3" "h4" "h5" "h6") :test #'string=)
                      (append-block))
                     ((member name '("p" "div" "section" "article" "main" "header"
                                     "blockquote" "table" "tr" "ul" "ol")
                              :test #'string=)
                      (append-block))
                     ((string= name "li")
                      (append-newline))
                     ((string= name "pre")
                      (append-newline)
                      (append-string "```")
                      (append-block))
                     ((string= name "code")
                      (unless (plusp pre-depth)
                        (append-string "`")))
                     ((member name '("strong" "b") :test #'string=)
                      (append-string "**"))
                     ((member name '("em" "i") :test #'string=)
                      (append-string "*"))
                     ((string= name "a")
                      (when href
                        (append-string "](")
                        (append-string href)
                        (append-string ")"))))))))
    (let ((length (length html))
          (position 0))
      (loop while (< position length)
            do (let ((lt (position #\< html :start position)))
                 (if (and lt (> lt position))
                     (let ((text (%html-decode-entities
                                  (subseq html position lt))))
                       (unless (suppressed-p)
                         (emit-text text))
                       (setf position lt))
                     (if (null lt)
                         (progn
                           (unless (suppressed-p)
                             (emit-text (%html-decode-entities
                                         (subseq html position length))))
                           (return))
                         (cond
                           ((%html-prefix-p html lt "<!--")
                            (let ((close (search "-->" html :start2 (+ lt 4))))
                              (setf position (if close (+ close 3) length))))
                           ((or (%html-prefix-p html lt "<!")
                                (%html-prefix-p html lt "<?"))
                            (let ((close (position #\> html :start (1+ lt))))
                              (setf position (if close (1+ close) length))))
                           (t
                            (let ((end (%html-tag-end html lt)))
                              (if (null end)
                                  (setf position length)
                                  (multiple-value-bind (closing self name attrs)
                                      (%html-parse-tag html lt end)
                                    (let ((was-suppressed (suppressed-p)))
                                      (if (and (not closing)
                                               (member name '("script" "style" "noscript"
                                                              "template")
                                                       :test #'string=))
                                          (let ((close (%find-ci
                                                        (concatenate 'string "</" name)
                                                        html :start end)))
                                            (setf position
                                                  (if close
                                                      (or (%html-tag-end html close) length)
                                                      length)))
                                          (progn
                                            (cond
                                              (closing
                                               (let ((match (position name stack
                                                                      :key (lambda (entry)
                                                                             (getf entry :name))
                                                                      :test #'string=)))
                                                 (when match
                                                   (dolist (entry (subseq stack 0 (1+ match)))
                                                     (emit-close entry))
                                                   (when (string= name "pre")
                                                     (when (plusp pre-depth) (decf pre-depth)))
                                                   (setf stack (subseq stack (1+ match))))))
                                              (self
                                               (unless (or was-suppressed (skip-tag-p name))
                                                 (emit-open name attrs)))
                                              (t
                                               (let* ((skip (skip-tag-p name))
                                                      (suppressed (or was-suppressed skip)))
                                                 (let ((entry (list :name name
                                                                    :suppressed suppressed
                                                                    :href nil)))
                                                   (push entry stack)
                                                   (when (string= name "pre")
                                                     (incf pre-depth))
                                                   (unless suppressed
                                                     (emit-open name attrs))))))
                                            (setf position end)))))))))))))
    (let* ((text (coerce buffer 'string))
           (lines (%web-split-lines text))
           (cleaned '())
           (previous-blank-p nil))
      (dolist (line lines)
        (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
          (if (zerop (length trimmed))
              (unless (or previous-blank-p (null cleaned))
                (push "" cleaned)
                (setf previous-blank-p t))
              (progn
                (push trimmed cleaned)
                (setf previous-blank-p nil)))))
      (let ((result (format nil "~{~A~^~%~}" (nreverse cleaned))))
        (if (> (%utf8-octet-length result) +web-max-extracted-bytes+)
            (nth-value 0 (%truncate-utf8 result +web-max-extracted-bytes+))
            result)))))))

(defun %html-extract-document (html)
  "Extract title, publication date, and Markdown body from HTML."
  (let* ((metadata (%html-extract-metadata html))
         (article (%html-find-element-range html "article"))
         (main (%html-find-element-range html "main"))
         (body (%html-find-element-range html "body"))
         (markdown nil))
    (flet ((extract-range (range)
             (when range
               (%html-to-markdown (subseq html (car range) (cdr range))))))
      (let ((article-markdown (extract-range article)))
        (when (and article-markdown
                   (>= (length article-markdown) 80))
          (setf markdown article-markdown)))
      (unless markdown
        (let ((main-markdown (extract-range main)))
          (when (and main-markdown
                     (>= (length main-markdown) 80))
            (setf markdown main-markdown))))
      (unless markdown
        (let ((body-markdown (extract-range body)))
          (when (and body-markdown (plusp (length body-markdown)))
            (setf markdown body-markdown))))
      (unless markdown
        (setf markdown (%html-to-markdown html))))
    (list :title (getf metadata :title)
          :published-at (getf metadata :published-at)
          :markdown markdown)))

;;; Bounded external process and file helpers for PDF extraction and curl bytes

(defun %web-make-private-temp-directory ()
  (loop for attempt from 0 below 1000
        for directory = (merge-pathnames
                         (format nil "ailisp-web-~D-~D/"
                                 (ailh-platform:platform-universal-time)
                                 (random 1000000000))
                         (uiop:temporary-directory))
        unless (probe-file directory)
          do (handler-case
                 (progn
                   (ailh-platform:platform-make-private-directory
                    (current-platform) (namestring directory))
                   (return directory))
               (error () nil))
        finally (error 'builtin-tool-error :reason "Could not allocate a private temp directory.")))

(defun %web-delete-directory-quietly (directory)
  (when (and directory (probe-file directory))
    (handler-case
        (uiop:delete-directory-tree directory :validate t :if-does-not-exist :ignore)
      (error () nil))))

(defun %web-write-file-bytes (path bytes)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :element-type '(unsigned-byte 8))
    (write-sequence bytes stream)
    (finish-output stream))
  path)

(defun %web-write-file-text (path text)
  (%web-write-file-bytes path (ailh-platform:utf8-string-to-octets text))
  path)

(defun %web-file-size (path)
  (handler-case
      (with-open-file (stream path
                              :direction :input
                              :element-type '(unsigned-byte 8)
                              :if-does-not-exist nil)
        (if stream (file-length stream) 0))
    (error () 0)))

(defun %web-read-file-bytes (path max-bytes)
  "Return (values octets truncated-p) for PATH bounded by MAX-BYTES."
  (handler-case
      (with-open-file (stream path
                              :direction :input
                              :element-type '(unsigned-byte 8)
                              :if-does-not-exist nil)
        (if (null stream)
            (values (make-array 0 :element-type '(unsigned-byte 8)) nil)
            (let* ((file-length (file-length stream))
                   (read-length (min file-length max-bytes))
                   (buffer (make-array read-length :element-type '(unsigned-byte 8))))
              (read-sequence buffer stream)
              (values buffer (> file-length max-bytes)))))
    (error ()
      (values (make-array 0 :element-type '(unsigned-byte 8)) nil))))

(defun %web-read-file-text (path max-bytes)
  (multiple-value-bind (bytes truncated-p) (%web-read-file-bytes path max-bytes)
    (values (%web-decode-utf8-bytes bytes) truncated-p)))

(defun %web-terminate-process (process)
  (when process
    (handler-case (ailh-platform:host-process-kill process :kill)
      (error () nil))))

(defun %web-wait-process (process &key timeout cancellation-token poll-function)
  (let ((start (ailh-platform:platform-now)))
    (loop
      (when (and cancellation-token
                 (tool-cancellation-requested-p cancellation-token))
        (%web-terminate-process process)
        (error 'tool-execution-cancelled
               :reason "Web document processing was cancelled."))
      (when (and poll-function
                 (eq (funcall poll-function) :stop))
        (%web-terminate-process process)
        (return :stopped))
      (unless (ailh-platform:host-process-alive-p process)
        (return (or (ailh-platform:host-process-exit-code process) -1)))
      (when (and timeout
                 (> (- (ailh-platform:platform-now) start) timeout))
        (%web-terminate-process process)
        (error 'tool-timeout-error
               :timeout timeout
               :reason "Web document processing exceeded its timeout."))
      (ailh-platform:platform-sleep 0.01))))
