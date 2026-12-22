(in-package #:lisp-harness.attachments)

;;; Base64 and deterministic content digest helpers

(defparameter +base64-alphabet+
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")

(defun %valid-octets-p (bytes)
  (and (vectorp bytes)
       (every (lambda (byte)
                (and (integerp byte) (<= 0 byte 255)))
              bytes)))

(defun %check-octets (bytes)
  (unless (%valid-octets-p bytes)
    (error 'invalid-attachment
           :reason "Attachment bytes must be a vector of octets (0-255)."))
  bytes)

(defun base64-encode-bytes (bytes)
  "Return standard base64 text for octet vector BYTES."
  (%check-octets bytes)
  (with-output-to-string (output)
    (let ((length (length bytes)))
      (loop for index from 0 below length by 3
            for b0 = (aref bytes index)
            for b1 = (if (< (1+ index) length) (aref bytes (1+ index)) 0)
            for b2 = (if (< (+ index 2) length) (aref bytes (+ index 2)) 0)
            for remaining = (- length index)
            do (let ((value (logior (ash b0 16) (ash b1 8) b2)))
                 (write-char (char +base64-alphabet+ (ldb (byte 6 18) value)) output)
                 (write-char (char +base64-alphabet+ (ldb (byte 6 12) value)) output)
                 (if (> remaining 1)
                     (write-char (char +base64-alphabet+ (ldb (byte 6 6) value)) output)
                     (write-char #\= output))
                 (if (> remaining 2)
                     (write-char (char +base64-alphabet+ (ldb (byte 6 0) value)) output)
                     (write-char #\= output)))))))

(defun %base64-value (character)
  (position character +base64-alphabet+ :test #'char=))

(defun base64-decode-string (text)
  "Decode standard base64 TEXT into an octet vector, signaling INVALID-ATTACHMENT on error."
  (unless (stringp text)
    (error 'invalid-attachment :reason "Base64 input must be a string."))
  (let ((compact (remove-if (lambda (character)
                              (member character '(#\Space #\Tab #\Newline #\Return)
                                      :test #'char=))
                            text)))
    (let ((length (length compact)))
      (unless (zerop (mod length 4))
        (error 'invalid-attachment
               :reason "Base64 input length must be a multiple of 4."))
      (let* ((padding
               (cond
                 ((and (>= length 2)
                       (char= (char compact (- length 1)) #\=)
                       (char= (char compact (- length 2)) #\=))
                  2)
                 ((and (>= length 1)
                       (char= (char compact (- length 1)) #\=))
                  1)
                 (t 0)))
             (pad-position
               (position #\= compact))
             (octet-count (- (* (floor length 4) 3) padding))
             (result (make-array octet-count :element-type '(unsigned-byte 8)))
             (output-index 0))
        (when (and pad-position
                   (/= pad-position (- length padding)))
          (error 'invalid-attachment :reason "Invalid base64 padding."))
        (loop for index from 0 below length by 4
              for c0 = (char compact index)
              for c1 = (char compact (1+ index))
              for c2 = (char compact (+ index 2))
              for c3 = (char compact (+ index 3))
              for v0 = (or (%base64-value c0)
                           (error 'invalid-attachment :reason "Invalid base64 character."))
              for v1 = (or (%base64-value c1)
                           (error 'invalid-attachment :reason "Invalid base64 character."))
              for v2 = (if (char= c2 #\=)
                           0
                           (or (%base64-value c2)
                               (error 'invalid-attachment :reason "Invalid base64 character.")))
              for v3 = (if (char= c3 #\=)
                           0
                           (or (%base64-value c3)
                               (error 'invalid-attachment :reason "Invalid base64 character.")))
              for value = (logior (ash v0 18) (ash v1 12) (ash v2 6) v3)
              do (when (< output-index octet-count)
                   (setf (aref result output-index) (ldb (byte 8 16) value))
                   (incf output-index))
                 (when (< output-index octet-count)
                   (setf (aref result output-index) (ldb (byte 8 8) value))
                   (incf output-index))
                 (when (< output-index octet-count)
                   (setf (aref result output-index) (ldb (byte 8 0) value))
                   (incf output-index)))
        result))))
(defun %fnv1a-64-octets (bytes)
  (let ((hash #xcbf29ce484222325)
        (prime #x100000001b3)
        (mask #xffffffffffffffff))
    (loop for byte across bytes
          do (setf hash
                   (logand mask
                           (logxor hash byte))
                   hash
                   (logand mask (* hash prime))))
    hash))

(defun octet-digest (bytes)
  "Return a deterministic lowercase 16-character hex digest for octet vector BYTES."
  (%check-octets bytes)
  (string-downcase (format nil "~16,'0X" (%fnv1a-64-octets bytes))))
