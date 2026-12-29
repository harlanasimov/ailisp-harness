(in-package #:ailh-skills)

;;; RFC-0022 deterministic SHA-256 and HMAC-SHA-256 utilities

(defparameter +sha256-initial-hash+
  #(#x6a09e667 #xbb67ae85 #x3c6ef372 #xa54ff53a
    #x510e527f #x9b05688c #x1f83d9ab #x5be0cd19))

(defparameter +sha256-round-constants+
  #(#x428a2f98 #x71374491 #xb5c0fbcf #xe9b5dba5 #x3956c25b #x59f111f1
    #x923f82a4 #xab1c5ed5 #xd807aa98 #x12835b01 #x243185be #x550c7dc3
    #x72be5d74 #x80deb1fe #x9bdc06a7 #xc19bf174 #xe49b69c1 #xefbe4786
    #x0fc19dc6 #x240ca1cc #x2de92c6f #x4a7484aa #x5cb0a9dc #x76f988da
    #x983e5152 #xa831c66d #xb00327c8 #xbf597fc7 #xc6e00bf3 #xd5a79147
    #x06ca6351 #x14292967 #x27b70a85 #x2e1b2138 #x4d2c6dfc #x53380d13
    #x650a7354 #x766a0abb #x81c2c92e #x92722c85 #xa2bfe8a1 #xa81a664b
    #xc24b8b70 #xc76c51a3 #xd192e819 #xd6990624 #xf40e3585 #x106aa070
    #x19a4c116 #x1e376c08 #x2748774c #x34b0bcb5 #x391c0cb3 #x4ed8aa4a
    #x5b9cca4f #x682e6ff3 #x748f82ee #x78a5636f #x84c87814 #x8cc70208
    #x90befffa #xa4506ceb #xbef9a3f7 #xc67178f2))

(defun %u32 (value)
  (logand value #xffffffff))

(defun %rotate-right-32 (value count)
  (let ((mask #xffffffff))
    (logand mask
            (logior (ash value (- count))
                    (ash value (- 32 count))))))

(defun %string-utf8-bytes (string)
  (let ((bytes '()))
    (loop for character across string
          for code = (char-code character)
          do (cond ((<= code #x7f)
                    (push code bytes))
                   ((<= code #x7ff)
                    (push (logior #x80 (logand code #x3f)) bytes)
                    (push (logior #xc0 (ash code -6)) bytes))
                   ((<= code #xffff)
                    (push (logior #x80 (logand code #x3f)) bytes)
                    (push (logior #x80 (logand (ash code -6) #x3f)) bytes)
                    (push (logior #xe0 (ash code -12)) bytes))
                   (t
                    (push (logior #x80 (logand code #x3f)) bytes)
                    (push (logior #x80 (logand (ash code -6) #x3f)) bytes)
                    (push (logior #x80 (logand (ash code -12) #x3f)) bytes)
                    (push (logior #xf0 (ash code -18)) bytes))))
    (coerce (nreverse bytes) 'vector)))

(defun %sha256-blocks (bytes)
  (let* ((length (length bytes))
         (bit-length (* length 8))
         (padded-length
           (let ((with-one (1+ length)))
             (* 64 (ceiling (+ with-one 8) 64))))
         (padded (make-array padded-length :initial-element 0)))
    (replace padded bytes)
    (setf (aref padded length) #x80)
    (loop for index from 0 below 8
          do (setf (aref padded (- padded-length 1 index))
                   (ldb (byte 8 (* 8 index)) bit-length)))
    padded))

(defun %sha256-compress (hash block)
  (let ((w (make-array 64 :initial-element 0)))
    (loop for index from 0 below 16
          for offset = (* index 4)
          do (setf (aref w index)
                   (logior (ash (aref block offset) 24)
                           (ash (aref block (+ offset 1)) 16)
                           (ash (aref block (+ offset 2)) 8)
                           (aref block (+ offset 3)))))
    (loop for index from 16 below 64
          for w15 = (aref w (- index 15))
          for w2 = (aref w (- index 2))
          do (setf (aref w index)
                   (%u32 (+ (aref w (- index 16))
                            (let ((s0 (logxor (%rotate-right-32 w15 7)
                                             (%rotate-right-32 w15 18)
                                             (ash w15 -3))))
                              (%u32 s0))
                            (aref w (- index 7))
                            (let ((s1 (logxor (%rotate-right-32 w2 17)
                                             (%rotate-right-32 w2 19)
                                             (ash w2 -10))))
                              (%u32 s1))))))
    (let ((a (aref hash 0)) (b (aref hash 1)) (c (aref hash 2)) (d (aref hash 3))
          (e (aref hash 4)) (f (aref hash 5)) (g (aref hash 6)) (h (aref hash 7)))
      (dotimes (index 64)
        (let* ((s1 (logxor (%rotate-right-32 e 6)
                           (%rotate-right-32 e 11)
                           (%rotate-right-32 e 25)))
               (ch (logxor (logand e f) (logand (lognot e) g)))
               (temp1 (%u32 (+ h s1 ch (aref +sha256-round-constants+ index)
                               (aref w index))))
               (s0 (logxor (%rotate-right-32 a 2)
                           (%rotate-right-32 a 13)
                           (%rotate-right-32 a 22)))
               (maj (logxor (logand a b) (logand a c) (logand b c)))
               (temp2 (%u32 (+ s0 maj))))
          (setf h g g f f e e (%u32 (+ d temp1)) d c c b b a
                a (%u32 (+ temp1 temp2)))))
      (let ((values (list a b c d e f g h))
            (index 0))
        (dolist (value values)
          (setf (aref hash index)
                (%u32 (+ (aref hash index) value)))
          (incf index))))))

(defun %bytes-to-hex (bytes)
  (with-output-to-string (stream)
    (loop for byte across bytes
          do (format stream "~2,'0x" byte))))

(defun sha256-hex (value)
  "Return lowercase SHA-256 hex digest of VALUE (string, octet vector, or list)."
  (let ((bytes (cond ((stringp value) (%string-utf8-bytes value))
                     ((typep value '(vector (unsigned-byte 8))) value)
                     ((and (listp value)
                           (every (lambda (item)
                                    (and (integerp item)
                                         (<= 0 item 255)))
                                  value))
                      (coerce value '(vector (unsigned-byte 8))))
                     (t (%string-utf8-bytes (format nil "~S" value))))))
    (let ((hash (copy-seq +sha256-initial-hash+))
          (padded (%sha256-blocks bytes)))
      (loop for offset from 0 below (length padded) by 64
            do (%sha256-compress hash (subseq padded offset (+ offset 64))))
      (let ((digest (make-array 32 :element-type '(unsigned-byte 8))))
        (loop for word across hash
              for offset from 0 by 4
              do (setf (aref digest offset) (ldb (byte 8 24) word)
                       (aref digest (+ offset 1)) (ldb (byte 8 16) word)
                       (aref digest (+ offset 2)) (ldb (byte 8 8) word)
                       (aref digest (+ offset 3)) (ldb (byte 8 0) word)))
        (%bytes-to-hex digest)))))

(defun hmac-sha256-hex (key message)
  "Return lowercase HMAC-SHA-256 hex for KEY and MESSAGE strings."
  (let* ((key-bytes (if (typep key '(vector (unsigned-byte 8)))
                        key
                        (%string-utf8-bytes key)))
         (block-size 64))
    (when (> (length key-bytes) block-size)
      (setf key-bytes
            (coerce (loop for index from 0 below 32
                          for pair = (subseq (sha256-hex key-bytes)
                                             (* index 2) (+ (* index 2) 2))
                          collect (parse-integer pair :radix 16))
                    '(vector (unsigned-byte 8)))))
    (let* ((padded-key (make-array block-size :initial-element 0))
           (message-bytes (%string-utf8-bytes message)))
      (replace padded-key key-bytes)
      (let* ((inner-pad (map 'vector (lambda (byte) (logxor byte #x36))
                             padded-key))
             (outer-pad (map 'vector (lambda (byte) (logxor byte #x5c))
                             padded-key))
             (inner-input (concatenate '(vector (unsigned-byte 8))
                                       inner-pad message-bytes))
             (inner-hash (sha256-hex inner-input))
             (outer-input
               (concatenate '(vector (unsigned-byte 8))
                            outer-pad
                            (coerce (loop for index from 0 below 32
                                          for pair = (subseq inner-hash
                                                             (* index 2)
                                                             (+ (* index 2) 2))
                                          collect (parse-integer pair :radix 16))
                                    '(vector (unsigned-byte 8))))))
        (sha256-hex outer-input)))))

(defun constant-time-string-equal-p (left right)
  "Compare two strings without short-circuiting on the first mismatch."
  (let ((left-string (or left ""))
        (right-string (or right "")))
    (let ((difference (logxor (length left-string) (length right-string))))
      (dotimes (index (max (length left-string) (length right-string)))
        (setf difference
              (logior difference
                      (logxor (if (< index (length left-string))
                                  (char-code (char left-string index))
                                  0)
                              (if (< index (length right-string))
                                  (char-code (char right-string index))
                                  0)))))
      (zerop difference))))
