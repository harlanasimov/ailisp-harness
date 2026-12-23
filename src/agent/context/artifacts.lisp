(in-package #:ailh-context)

(defun artifact-to-event (artifact &key source-sequence turn step metadata)
  "Create an ARTIFACT-EVENT referencing ARTIFACT."
  (check-type artifact artifact)
  (agent-runtime-make-artifact-event
   :artifact-id (artifact-id artifact)
   :kind (artifact-kind artifact)
   :locator (artifact-locator artifact)
   :media-type (artifact-media-type artifact)
   :size (artifact-size artifact)
   :digest (artifact-digest artifact)
   :source-sequence source-sequence
   :metadata (or metadata
                 (when (artifact-metadata artifact)
                   (artifact-metadata artifact)))
   :turn turn
   :step step))
