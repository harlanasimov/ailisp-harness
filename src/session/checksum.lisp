(in-package #:lisp-harness.session)

(defun %canonical-sexp-string (form)
  "Print FORM deterministically for checksums and byte-stable fixtures."
  (let ((*print-readably* t)
        (*print-pretty* nil)
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil))
    (prin1-to-string form)))

(defun %fnv1a-64 (string)
  (let ((hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for character across string
          do (setf hash
                   (logand mask
                           (logxor hash (char-code character)))
                   hash
                   (logand mask (* hash prime))))
    hash))

(defun %session-checksum (form)
  "Return a deterministic 16-character hexadecimal checksum for FORM."
  (format nil "~16,'0X" (%fnv1a-64 (%canonical-sexp-string form))))

(defun %checksum-matches-p (form checksum)
  (and (stringp checksum)
       (string-equal checksum (%session-checksum form))))
