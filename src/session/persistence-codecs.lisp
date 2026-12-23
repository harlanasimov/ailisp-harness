(in-package #:ailh-session)

;;; Session-owned persistence codec registrations

(defun register-session-persistence-codecs
    (&optional (registry (current-persistence-codec-registry)))
  "Register session snapshot/codec descriptors in persistence codec REGISTRY."
  (register-persistence-snapshot-codec
   registry
   :source-reference "session-snapshot"
   :version +session-format-version+
   :encoder #'encode-session-snapshot
   :decoder #'decode-session-snapshot
   :owner :session
   :metadata (list :category :definition-snapshot
                   :description "Legacy version-1 session snapshot")
   :replace t)
  registry)

(register-session-persistence-codecs (current-persistence-codec-registry))
