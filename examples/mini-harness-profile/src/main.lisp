(in-package #:mini-harness-profile)

(defun run-app (&key plugin-directory artifact-directory)
  "Run the profile-driven mini-harness and protected-service governance demos."
  (format t "== profile-driven mini-harness ==~%")
  (let ((main-summary (run-main-profile :plugin-directory plugin-directory
                                        :artifact-directory artifact-directory)))
    (format t "== protected service governance ==~%")
    (run-protected-service-demo)
    (format t "profile mini-harness completed~%")
    main-summary))
