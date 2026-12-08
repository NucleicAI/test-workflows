version 1.0

# Tests the file handling that Cromwell adds around a task on GCP Batch: copying a File input to the
# VM, saving a checkpoint file while the task runs, and copying a File output back. README.md says
# how to check the result.

workflow file_transfer {
  input {
    File input_file
    # SHA-256 of input_file, in lowercase hex.
    String input_sha256
    # Longer than Cromwell's checkpoint interval, which is 10 minutes by default.
    Int wait_seconds = 900
  }

  call transfer {
    input:
      input_file = input_file,
      input_sha256 = input_sha256,
      wait_seconds = wait_seconds
  }

  output {
    File output_file = transfer.output_file
  }
}

task transfer {
  input {
    File input_file
    String input_sha256
    Int wait_seconds
  }

  # The input and its copy, with some room to spare.
  Int disk_gb = ceil(2 * size(input_file, "GB")) + 10

  meta {
    # No call caching: a cached result would mean that nothing was copied.
    volatile: true
  }

  command <<<
    set -euo pipefail

    actual=$(sha256sum < "~{input_file}" | cut -d' ' -f1)
    if [ "$actual" != "~{input_sha256}" ]; then
      echo "input_file has SHA-256 $actual, expected ~{input_sha256}" >&2
      exit 1
    fi

    # Cromwell uploads this file when the job starts, while it is still empty, and then once per
    # interval. So the task has to wait for the second upload.
    echo "written by the task at $(date -u '+%Y-%m-%dT%H:%M:%SZ')" >> checkpoint.txt
    sleep ~{wait_seconds}

    cp "~{input_file}" output.bin
  >>>

  output {
    File output_file = "output.bin"
  }

  runtime {
    docker: "ubuntu:26.04"
    cpu: 1
    memory: "2 GB"
    disks: "local-disk " + disk_gb + " SSD"
    checkpointFile: "checkpoint.txt"
  }
}
