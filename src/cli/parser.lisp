(in-package #:ailh-cli)

;;; Clingon-backed CLI argument parsing

(defun %cli-missing-option-name (condition)
  (let ((option (missing-option-argument-item condition)))
    (or (option-long-name option)
        (let ((short (option-short-name option)))
          (and short (format nil "~C" short)))
        "option")))

(defun %cli-command-positional (command)
  (append (rest (command-full-path command))
          (command-arguments command)))

(defun %parse-cli-arguments (arguments)
  (unless (listp arguments)
    (%usage-error "CLI arguments must be a list of strings."))
  (dolist (argument arguments)
    (unless (stringp argument)
      (%usage-error "CLI arguments must be strings.")))
  (let* ((root (%cli-root-command))
         (command
           (handler-bind
               ((unknown-command
                  (lambda (condition)
                    (if (find-restart 'treat-as-argument condition)
                        (treat-as-argument condition)
                        (%usage-error
                         (format nil "Unknown command ~A. Use `help` for usage."
                                 (unknown-command-name condition)))))))
             (handler-case
                 (parse-command-line root arguments)
               (unknown-option (condition)
                 (%usage-error (format nil "Unknown CLI option ~A."
                                       (unknown-option-name condition))))
               (missing-option-argument (condition)
                 (%usage-error (format nil "Option --~A requires a value."
                                       (%cli-missing-option-name condition))))
               (option-derive-error (condition)
                 (%usage-error (option-derive-error-reason condition)))))))
    (values (%cli-command-positional command)
            (%cli-options-from-command command)
            command)))
