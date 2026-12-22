(asdf:defsystem "ailh"
  :description "Compatibility alias for the AILisp Harness kernel system."
  :version (:read-file-line "VERSION")
  :depends-on ("ailh.kernel")
  :in-order-to ((test-op (test-op "ailh-tests"))))

;;; Register the target topology.
(eval-when (:load-toplevel :execute)
  (let* ((this-file (or *load-truename* #P"ailh.asd"))
         (directory (make-pathname :name nil :type nil :defaults this-file)))
    (asdf:load-asd (merge-pathnames "ailh.kernel.asd" directory))
    (dolist (name '("ailh.foundation" "ailh.llm" "ailh.tools"
                    "ailh.execution" "ailh.agent" "ailh.session"
                    "ailh.orchestration" "ailh.integrations" "ailh.control"
                    "ailh.cli" "ailh.product"))
      (asdf:load-asd (merge-pathnames (concatenate 'string name ".asd")
                                      directory)))
    (asdf:load-asd (merge-pathnames "ailh-plugin-example.asd" directory))))
