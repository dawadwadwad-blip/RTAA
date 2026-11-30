import json
import os
import tempfile
import time


def write_text(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, staging = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as output:
            output.write(text)
            output.flush()
            os.fsync(output.fileno())
        # OneDrive or an open dashboard can briefly hold the destination on Windows.
        for attempt in range(8):
            try:
                os.replace(staging, path)
                break
            except PermissionError:
                if os.name != "nt" or attempt == 7:
                    raise
                time.sleep(min(0.8, 0.05 * 2**attempt))
    finally:
        if os.path.exists(staging):
            os.unlink(staging)


def write_json(path, record):
    write_text(path, json.dumps(record, indent=2, sort_keys=True) + "\n")
