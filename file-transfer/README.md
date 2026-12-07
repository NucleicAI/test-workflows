# File transfer test

Tests the file handling that Cromwell adds around every task on GCP Batch. Run it after changing the
Cloud CLI image that Cromwell uses (`google.cloud-sdk-image-url` in its configuration) or Cromwell
itself. All three steps below call that image's `gsutil`.

| Step | What the workflow does | If the step breaks |
|---|---|---|
| Copy inputs to the VM | Takes a `File` input and checks its SHA-256 | The task fails |
| Copy outputs to the bucket | Returns a copy of the input as a `File` output | The task fails |
| Save checkpoints | Sets `checkpointFile` and runs past the second upload | **Nothing fails.** Cromwell ignores checkpoint errors, so check it [by hand](#check-the-checkpoints) |

## Run it

1. Upload a file and note its checksum:

   ```bash
   head -c 10000000 /dev/urandom > input.bin
   sha256sum input.bin
   gcloud storage cp input.bin gs://<BUCKET>/<PREFIX>/input.bin
   ```

2. Put the path and the checksum in `file_transfer.inputs.json`, and fill in
   `file_transfer.options.json`. If you submit through a service that sets Cromwell's options itself,
   you don't need the options file.
3. Submit the workflow, for example:

   ```bash
   curl -X POST http://<cromwell-host>/api/workflows/v1 \
     -F workflowSource=@file-transfer/file_transfer.wdl \
     -F workflowInputs=@file-transfer/file_transfer.inputs.json \
     -F workflowOptions=@file-transfer/file_transfer.options.json
   ```

The task waits 15 minutes (`wait_seconds`), because Cromwell saves a checkpoint every 10 minutes. If
your Cromwell sets a longer `checkpointing-interval`, raise `wait_seconds` above it. The task is never
call-cached, so every run copies the files again.

When it finishes, the output has the same checksum as the input:

```bash
gcloud storage cat gs://<BUCKET>/<PREFIX>/file_transfer/<WORKFLOW_ID>/call-transfer/output.bin | sha256sum
```

## Check the checkpoints

Do one of these.

**While the task runs,** read the checkpoint from the bucket:

```bash
gcloud storage cat gs://<BUCKET>/<PREFIX>/file_transfer/<WORKFLOW_ID>/call-transfer/__checkpointing/checkpoint.txt
```

For about the first 10 minutes the file is empty, because the first upload happens before the task has
written anything. After the second upload it must print `written by the task at <time>`. You have about
5 minutes to see that: Cromwell deletes the file when the task succeeds.

**After the run,** read the job's log. It is in Cloud Logging, under `batch_task_logs` in the project
that ran the job, or in `call-transfer/transfer.log` in the bucket if Cromwell's `batch.logs-policy` is
`PATH`. This sequence must appear at least twice, with no `gsutil` error inside it:

```
CHECKPOINTING: Making local copy of /mnt/disks/cromwell_root/checkpoint.txt
CHECKPOINTING: Uploading new checkpoint content
CHECKPOINTING: Replacing cloud checkpoint file with new content
CHECKPOINTING: Sleeping for 10 minutes before next checkpoint
```

The lines alone prove nothing: Cromwell prints them even when the upload between them fails.

Two `No URLs matched` errors outside the sequence are normal: one at the start, when there is no
earlier checkpoint to restore, and one at the end, when Cromwell deletes a temporary file that is
already gone.

## Validate changes

```bash
bash alphafold/validate.sh file-transfer/file_transfer.wdl file-transfer/file_transfer.inputs.json
```
