(in-package #:ailh-execution-adapters)

;;; Advanced execution adapter port methods

(defmethod ailh-execution-core:advanced-terminal-shell ((execution advanced-execution))
  (advanced-execution-terminal-shell execution))

(defmethod ailh-execution-core:advanced-code-executables ((execution advanced-execution))
  (advanced-execution-code-executables execution))

(defmethod ailh-execution-core:advanced-worktree-git-executable ((execution advanced-execution))
  (advanced-execution-worktree-git-executable execution))

(defmethod ailh-execution-core:advanced-workspace-for ((execution advanced-execution)
                                                       execution-context fallback)
  (advanced-execution-workspace-for execution execution-context fallback))

(defmethod ailh-execution-core:advanced-terminal-open ((execution advanced-execution)
                                                       execution-context
                                                       &key working-directory mode)
  (terminal-manager-open (advanced-execution-terminal-manager execution)
                         execution-context
                         :working-directory working-directory
                         :mode mode))

(defmethod ailh-execution-core:advanced-terminal-send ((execution advanced-execution)
                                                       execution-context session-id input
                                                       &key (newline t) (wait-ms 200))
  (terminal-manager-send (advanced-execution-terminal-manager execution)
                         execution-context session-id input
                         :newline newline
                         :wait-ms wait-ms))

(defmethod ailh-execution-core:advanced-terminal-read ((execution advanced-execution)
                                                       execution-context session-id
                                                       &key (wait-ms 0))
  (terminal-manager-read (advanced-execution-terminal-manager execution)
                         execution-context session-id
                         :wait-ms wait-ms))

(defmethod ailh-execution-core:advanced-terminal-close ((execution advanced-execution)
                                                        session-id
                                                        &key execution-context)
  (terminal-manager-close (advanced-execution-terminal-manager execution)
                          session-id
                          :execution-context execution-context))

(defmethod ailh-execution-core:advanced-terminal-list ((execution advanced-execution))
  (terminal-manager-list (advanced-execution-terminal-manager execution)))

(defmethod ailh-execution-core:advanced-run-code ((execution advanced-execution)
                                                  execution-context workspace directory arguments)
  (run-code-adapter-execute (advanced-execution-run-code-adapter execution)
                            execution-context workspace directory arguments))

(defmethod ailh-execution-core:advanced-browser-action ((execution advanced-execution)
                                                        action
                                                        &key session-id url selector text
                                                          execution-context)
  (advanced-execution-browser-action execution action
                                     :session-id session-id
                                     :url url
                                     :selector selector
                                     :text text
                                     :execution-context execution-context))

(defmethod ailh-execution-core:advanced-computer-action ((execution advanced-execution)
                                                         action
                                                         &key x y button text key
                                                           execution-context)
  (advanced-execution-computer-action execution action
                                      :x x
                                      :y y
                                      :button button
                                      :text text
                                      :key key
                                      :execution-context execution-context))

(defmethod ailh-execution-core:advanced-worktree-create ((execution advanced-execution)
                                                         execution-context name
                                                         &key branch)
  (worktree-manager-create (advanced-execution-worktree-manager execution)
                           execution-context name
                           :branch branch))

(defmethod ailh-execution-core:advanced-worktree-enter ((execution advanced-execution)
                                                        execution-context name)
  (worktree-manager-enter (advanced-execution-worktree-manager execution)
                          execution-context name))

(defmethod ailh-execution-core:advanced-worktree-exit ((execution advanced-execution)
                                                       execution-context)
  (worktree-manager-exit (advanced-execution-worktree-manager execution)
                         execution-context))

(defmethod ailh-execution-core:advanced-worktree-list ((execution advanced-execution)
                                                       &key execution-context)
  (worktree-manager-list (advanced-execution-worktree-manager execution)
                         :execution-context execution-context))

(defmethod ailh-execution-core:advanced-worktree-active ((execution advanced-execution)
                                                         execution-context)
  (worktree-manager-active (advanced-execution-worktree-manager execution)
                           execution-context))

(defmethod ailh-execution-core:advanced-worktree-remove ((execution advanced-execution)
                                                         execution-context name)
  (worktree-manager-remove (advanced-execution-worktree-manager execution)
                           execution-context name))
