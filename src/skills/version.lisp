(in-package #:ailh-skills)

;;; RFC-0022 semantic version parsing and constraint matching

(defun %parse-version (version)
  (unless (and (stringp version) (plusp (length version)))
    (error 'invalid-skill
           :reason (format nil "Version must be a non-empty string, got ~S." version)))
  (let* ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) version))
         (without-prefix (if (and (plusp (length trimmed))
                                  (char= (char trimmed 0) #\v))
                             (subseq trimmed 1)
                             trimmed))
         (plus-index (position #\+ without-prefix))
         (without-build (if plus-index
                            (subseq without-prefix 0 plus-index)
                            without-prefix))
         (dash-index (position #\- without-build))
         (core (if dash-index
                   (subseq without-build 0 dash-index)
                   without-build))
         (prerelease (if dash-index
                         (subseq without-build (1+ dash-index))
                         nil)))
    (let ((components
            (handler-case
                (mapcar (lambda (part)
                          (let ((number (parse-integer part :junk-allowed t)))
                            (unless (and number
                                         (not (minusp number))
                                         (string= part (format nil "~D" number)))
                              (error 'invalid-skill
                                     :reason (format nil "Invalid version component ~S."
                                                     part)))
                            number))
                        (uiop:split-string core :separator "."))
              (error (condition)
                (if (typep condition 'skill-error)
                    (error condition)
                    (error 'invalid-skill
                           :reason (format nil "Invalid version ~S." version)))))))
      (unless (and (<= 1 (length components) 3)
                   (every (lambda (part) (and (integerp part) (not (minusp part))))
                          components))
        (error 'invalid-skill
               :reason (format nil "Invalid semantic version ~S." version)))
      (let ((major (first components))
            (minor (or (second components) 0))
            (patch (or (third components) 0)))
        (when prerelease
          (when (or (zerop (length prerelease))
                    (some (lambda (character)
                            (not (or (alphanumericp character)
                                     (member character '(#\. #\-) :test #'char=))))
                          prerelease))
            (error 'invalid-skill
                   :reason (format nil "Invalid prerelease in version ~S." version))))
        (list major minor patch prerelease trimmed)))))

(defun valid-version-string-p (version)
  "Return true when VERSION is a syntactically valid semantic version."
  (handler-case (progn (%parse-version version) t)
    (skill-error () nil)))

(defun version-compare (left right)
  "Compare semantic versions LEFT and RIGHT.

Returns :LESS, :EQUAL, or :GREATER."
  (let* ((left-parsed (%parse-version left))
         (right-parsed (%parse-version right))
         (left-pre (fourth left-parsed))
         (right-pre (fourth right-parsed)))
    (labels ((compare-numbers (l r)
               (cond ((< l r) :less)
                     ((> l r) :greater)
                     (t :equal))))
      (loop for l in (subseq left-parsed 0 3)
            for r in (subseq right-parsed 0 3)
            for result = (compare-numbers l r)
            when (not (eq result :equal))
              do (return-from version-compare result))
      (cond ((and (null left-pre) (null right-pre)) :equal)
            ((null left-pre) :greater)
            ((null right-pre) :less)
            (t (let ((left-parts (uiop:split-string left-pre :separator "."))
                     (right-parts (uiop:split-string right-pre :separator ".")))
                 (loop for l in left-parts
                       for r in right-parts
                       do (cond ((string= l r))
                                ((and (every #'digit-char-p l)
                                      (every #'digit-char-p r))
                                 (if (< (parse-integer l) (parse-integer r))
                                     (return-from version-compare :less)
                                     (return-from version-compare :greater)))
                                (t (return-from version-compare
                                     (if (string< l r) :less :greater))))
                 (cond ((< (length left-parts) (length right-parts)) :less)
                       ((> (length left-parts) (length right-parts)) :greater)
                       (t :equal)))))))))

(defun version-greater-p (left right)
  (eq (version-compare left right) :greater))

(defun version-greater-or-equal-p (left right)
  (member (version-compare left right) '(:greater :equal) :test #'eq))

(defun version-equal-p (left right)
  (eq (version-compare left right) :equal))

(defun %satisfies-single-constraint-p (version constraint)
  (let* ((trimmed (string-trim '(#\Space #\Tab) constraint))
         (length (length trimmed)))
    (cond
      ((or (string= trimmed "") (string= trimmed "*") (string= trimmed ">=0.0.0"))
       t)
      ((and (>= length 2) (string= ">=" trimmed :end1 2 :end2 2))
       (version-greater-or-equal-p version (subseq trimmed 2)))
      ((and (>= length 2) (string= "<=" trimmed :end1 2 :end2 2))
       (member (version-compare version (subseq trimmed 2))
               '(:less :equal) :test #'eq))
      ((and (>= length 1) (char= (char trimmed 0) #\>))
       (version-greater-p version (subseq trimmed 1)))
      ((and (>= length 1) (char= (char trimmed 0) #\<))
       (eq (version-compare version (subseq trimmed 1)) :less))
      ((and (>= length 1) (char= (char trimmed 0) #\=))
       (version-equal-p version (subseq trimmed 1)))
      ((and (>= length 1) (char= (char trimmed 0) #\^))
       (let* ((base (subseq trimmed 1))
              (parts (%parse-version base))
              (major (first parts))
              (minor (second parts))
              (patch (third parts))
              (upper (cond ((plusp major) (format nil "~D.0.0" (1+ major)))
                           ((plusp minor) (format nil "0.~D.0" (1+ minor)))
                           (t (format nil "0.0.~D" (1+ patch))))))
         (and (version-greater-or-equal-p version base)
              (eq (version-compare version upper) :less))))
      ((and (>= length 1) (char= (char trimmed 0) #\~))
       (let* ((base (subseq trimmed 1))
              (parts (%parse-version base))
              (major (first parts))
              (minor (second parts))
              (upper (format nil "~D.~D.0" major (1+ minor))))
         (and (version-greater-or-equal-p version base)
              (eq (version-compare version upper) :less))))
      (t (version-equal-p version trimmed)))))

(defun version-satisfies-p (version constraint)
  "Return true when VERSION satisfies CONSTRAINT string or list of constraints.

Supports exact versions, >=, <=, >, <, =, caret (^), tilde (~), wildcard *, and
space-separated conjunctions."
  (when (listp constraint)
    (return-from version-satisfies-p
      (if (and constraint (every (lambda (item) (and item (symbolp item))) constraint))
          (some (lambda (item) (version-satisfies-p version item)) constraint)
          (every (lambda (item) (version-satisfies-p version item)) constraint))))
  (%parse-version version)
  (unless (and (stringp constraint) (plusp (length constraint)))
    (error 'invalid-skill
           :reason (format nil "Version constraint must be a non-empty string, got ~S."
                           constraint)))
  (every (lambda (part)
           (%satisfies-single-constraint-p
            version (string-trim '(#\Space #\Tab #\,) part)))
         (remove "" (uiop:split-string constraint :separator '(#\Space #\Tab #\,))
                 :test #'string=)))
