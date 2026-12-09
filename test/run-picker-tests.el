;;; run-picker-tests.el --- Isolated interactive picker tests -*- lexical-binding: t; -*-

;;; Commentary:
;; Run from the repository root with Consult, Vertico, and Evil installed:
;; emacs -Q -nw -l test/run-picker-tests.el
;; This process exits after testing; do not load it in a working Emacs.

;;; Code:

(require 'package)
(package-initialize)
(require 'ert)

(when noninteractive
  (error "Picker tests require an interactive Emacs process"))

(let* ((test-dir (file-name-directory (or load-file-name buffer-file-name)))
       (root (file-name-directory (directory-file-name test-dir))))
  (add-to-list 'load-path root)
  (require 'agent-recall)
  (load (expand-file-name "test-picker-integration.el" test-dir) nil t))

(let ((stats (ert-run-tests-batch "^test-picker-real-")))
  (kill-emacs (if (zerop (ert-stats-completed-unexpected stats)) 0 1)))

;;; run-picker-tests.el ends here
