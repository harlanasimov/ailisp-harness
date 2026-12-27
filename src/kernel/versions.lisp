(in-package #:ailh-kernel)

(defun parse-version-string (version)
  "Parse VERSION as a list of non-negative integers separated by dots."
  (check-type version string)
  (let ((length (length version))
        (start 0)
        (parts '()))
    (when (zerop length)
      (error 'invalid-version-string :version version))
    (loop for index from 0 to length
          when (or (= index length) (char= (char version index) #\.))
            do (let ((part (subseq version start index)))
                 (when (zerop (length part))
                   (error 'invalid-version-string :version version))
                 (unless (every #'digit-char-p part)
                   (error 'invalid-version-string :version version))
                 (push (parse-integer part) parts)
                 (setf start (1+ index))))
    (nreverse parts)))

(defun compare-versions (first-version second-version)
  "Compare two dotted numeric version strings.

Return -1 when FIRST-VERSION is older, 0 when equal, and 1 when newer.
Missing trailing components are treated as zero, so \"1.0\" equals \"1.0.0\"."
  (let* ((first (parse-version-string first-version))
         (second (parse-version-string second-version))
         (length (max (length first) (length second))))
    (loop for index below length
          for left = (or (nth index first) 0)
          for right = (or (nth index second) 0)
          do (cond ((< left right) (return-from compare-versions -1))
                   ((> left right) (return-from compare-versions 1))))
    0))

(defun %validate-version-string (version)
  (parse-version-string version)
  version)

(defun %version-satisfies-p (version requirement)
  "Return true when VERSION satisfies the inclusive bounds in REQUIREMENT."
  (let ((min-version (getf requirement :min-version))
        (max-version (getf requirement :max-version)))
    (and (or (null min-version)
             (>= (compare-versions version min-version) 0))
         (or (null max-version)
             (<= (compare-versions version max-version) 0)))))

(defun %validate-plugin-dependency-requirements (plugin)
  "Validate PLUGIN's version requirement declarations and return them."
  (let ((requirements (plugin-dependency-requirements plugin))
        (declared (append (plugin-required-dependencies plugin)
                          (plugin-optional-dependencies plugin)))
        (seen '()))
    (flet ((invalid (requirement reason)
             (error 'invalid-plugin-version-requirement
                    :plugin plugin
                    :requirement requirement
                    :reason reason)))
      (unless (listp requirements)
        (invalid requirements "Version requirements must be a list."))
      (dolist (requirement requirements)
        (unless (and (listp requirement)
                     (evenp (length requirement))
                     (not (null requirement)))
          (invalid requirement "Requirement must be a non-empty property list."))
        (let ((allowed '(:id :min-version :max-version))
              (keys '()))
          (loop for (key nil) on requirement by #'cddr
                do (unless (member key allowed :test #'eq)
                     (invalid requirement (format nil "Unknown requirement key ~S." key)))
                   (when (member key keys :test #'eq)
                     (invalid requirement (format nil "Duplicate requirement key ~S." key)))
                   (push key keys)))
        (let* ((dependency-id (getf requirement :id))
               (min-supplied (%plist-has-key-p requirement :min-version))
               (max-supplied (%plist-has-key-p requirement :max-version))
               (min-version (getf requirement :min-version))
               (max-version (getf requirement :max-version)))
          (unless (and dependency-id (symbolp dependency-id))
            (invalid requirement "Requirement :ID must be a non-nil symbol."))
          (unless (or min-supplied max-supplied)
            (invalid requirement "Requirement must specify :MIN-VERSION or :MAX-VERSION."))
          (when (member dependency-id seen :test #'eq)
            (invalid requirement (format nil "Duplicate requirement for ~S." dependency-id)))
          (unless (member dependency-id declared :test #'eq)
            (invalid requirement
                     (format nil "Requirement id ~S is not declared in dependencies or optional dependencies."
                             dependency-id)))
          (push dependency-id seen)
          (when min-supplied
            (unless (stringp min-version)
              (invalid requirement ":MIN-VERSION must be a string."))
            (handler-case (%validate-version-string min-version)
              (invalid-version-string ()
                (invalid requirement (format nil "Invalid :MIN-VERSION ~S." min-version)))))
          (when max-supplied
            (unless (stringp max-version)
              (invalid requirement ":MAX-VERSION must be a string."))
            (handler-case (%validate-version-string max-version)
              (invalid-version-string ()
                (invalid requirement (format nil "Invalid :MAX-VERSION ~S." max-version)))))
          (when (and min-supplied max-supplied
                     (> (compare-versions min-version max-version) 0))
            (invalid requirement "Minimum version exceeds maximum version.")))))
    requirements))
