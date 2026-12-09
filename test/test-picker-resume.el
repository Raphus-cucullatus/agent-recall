;;; test-picker-resume.el --- Resume after picker cleanup -*- lexical-binding: t; -*-

;;; Commentary:
;; Exercise the reader's quit/unwind path without starting an agent process.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'agent-recall-consult)

(defun agent-recall-test--resume-after-picker (command existing &optional failure)
  "Run COMMAND from a suspended picker, with EXISTING as its live shell.
When FAILURE is non-nil, simulate a failed deferred resume."
  (let ((transcript (generate-new-buffer " *recall-resume-transcript*"))
        (agent-recall--navigation-sessions nil)
        session deferred events)
    (unwind-protect
        (cl-letf
            (((symbol-function 'consult--read)
              (lambda (&rest _)
                (setq session (car agent-recall--navigation-sessions))
                (setf (agent-recall--navigation-session-state session) 'suspended
                      (agent-recall--navigation-session-valid-function session)
                      (lambda (_) t)
                      (agent-recall--navigation-session-abort-function session)
                      (lambda (_)
                        (push 'abort events)
                        (signal 'quit nil)))
                (agent-recall--navigation-attach session transcript)
                (with-current-buffer transcript
                  (setq-local buffer-file-name "/tmp/recall-resume.md"
                              agent-recall--transcript-session-id "session")
                  (funcall command))))
             ((symbol-function 'run-at-time)
              (lambda (delay repeat function &rest arguments)
                (should (equal delay 0))
                (should-not repeat)
                (setq deferred (cons function arguments))))
             ((symbol-function 'agent-recall--find-session-buffer)
              (lambda (id)
                (should (equal id "session"))
                (push 'lookup events)
                existing))
             ((symbol-function 'agent-recall--display-buffer)
              (lambda (buffer)
                (should (eq buffer existing))
                (push 'display events)))
             ((symbol-function 'agent-recall--start-resume)
              (lambda (id file)
                (should (equal id "session"))
                (should (equal file "/tmp/recall-resume.md"))
                (push 'start events)
                (when failure (user-error "Resume failed")))))
          (should-not
           (agent-recall-consult--suspendable-read
            'browse '("one") nil (make-hash-table :test 'equal)))
          (should (equal events '(abort)))
          (should deferred)
          (should-not agent-recall--navigation-sessions)
          (should (eq (agent-recall--navigation-session-state session) 'closed))
          (should-not (agent-recall--navigation-session-pending-action session))
          (should-not (buffer-local-value 'agent-recall--navigation-origins
                                         transcript))
          (if failure
              (should-error (apply (car deferred) (cdr deferred)) :type 'user-error)
            (apply (car deferred) (cdr deferred)))
          (nreverse events))
      (kill-buffer transcript))))

(ert-deftest test-picker-resume-existing-shell-after-cleanup ()
  "Switching to an existing shell must wait until the picker is closed."
  (with-temp-buffer
    (should (equal (agent-recall-test--resume-after-picker
                    #'agent-recall-resume-current (current-buffer))
                   '(abort lookup display)))))

(ert-deftest test-picker-start-resume-after-cleanup ()
  "A new resume must retain its transcript metadata across picker cleanup."
  (should (equal (agent-recall-test--resume-after-picker
                  #'agent-recall-resume-current nil)
                 '(abort lookup start))))

(ert-deftest test-picker-force-resume-after-cleanup ()
  "Force resume must close the picker and ignore an existing shell."
  (with-temp-buffer
    (should (equal (agent-recall-test--resume-after-picker
                    #'agent-recall-force-resume-current (current-buffer))
                   '(abort start)))))

(ert-deftest test-picker-failed-resume-keeps-picker-closed ()
  "A deferred resume failure must not leave suspended input or origins."
  (should (equal (agent-recall-test--resume-after-picker
                  #'agent-recall-resume-current nil t)
                 '(abort lookup start))))

(ert-deftest test-picker-resume-rejects-unavailable-origin ()
  "Resume must not quit a different active minibuffer or start a shell."
  (with-temp-buffer
    (let ((session (agent-recall--navigation-session-create
                    :backend 'suspended :state 'suspended
                    :valid-function (lambda (_) nil))))
      (setq-local agent-recall--navigation-origins (list session)
                  agent-recall--transcript-session-id "session")
      (cl-letf (((symbol-function 'agent-recall--navigation-request-abort)
                 (lambda (_) (ert-fail "Aborted an unrelated picker")))
                ((symbol-function 'agent-recall--start-resume)
                 (lambda (&rest _) (ert-fail "Started before picker cleanup"))))
        (should-error (agent-recall-resume-current) :type 'user-error)
        (should-not (agent-recall--navigation-session-pending-action session))))))

(ert-deftest test-picker-resume-without-origin-is-immediate ()
  "Transcripts opened without a suspended picker retain direct resume."
  (with-temp-buffer
    (setq-local agent-recall--transcript-session-id "session")
    (let (started)
      (cl-letf (((symbol-function 'agent-recall--find-session-buffer)
                 (lambda (_) nil))
                ((symbol-function 'agent-recall--start-resume)
                 (lambda (&rest _) (setq started t)))
                ((symbol-function 'run-at-time)
                 (lambda (&rest _) (ert-fail "Deferred without a picker"))))
        (agent-recall-resume-current)
        (should started)))))

(ert-deftest test-picker-resume-from-persistent-results-is-immediate ()
  "A grep result buffer has no suspended input to close."
  (with-temp-buffer
    (setq-local agent-recall--navigation-origins
                (list (agent-recall--navigation-session-create
                       :backend 'persistent :state 'transcript))
                agent-recall--transcript-session-id "session")
    (let (started)
      (cl-letf (((symbol-function 'agent-recall--find-session-buffer)
                 (lambda (_) nil))
                ((symbol-function 'agent-recall--start-resume)
                 (lambda (&rest _) (setq started t)))
                ((symbol-function 'agent-recall--navigation-request-abort)
                 (lambda (_) (ert-fail "Aborted persistent results"))))
        (agent-recall-resume-current)
        (should started)))))

(ert-deftest test-picker-resume-missing-id-keeps-picker ()
  "A non-resumable transcript must leave its picker available."
  (with-temp-buffer
    (let ((session (agent-recall--navigation-session-create
                    :backend 'suspended :state 'suspended)))
      (setq-local agent-recall--navigation-origins (list session))
      (should-error (agent-recall-resume-current) :type 'user-error)
      (should (eq (agent-recall--navigation-session-state session) 'suspended))
      (should-not (agent-recall--navigation-session-pending-action session)))))

(provide 'test-picker-resume)
;;; test-picker-resume.el ends here
