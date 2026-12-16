#!/bin/bash
# Export the compact inference checkpoint. No training recordings are needed.
set -euo pipefail
cd "$(dirname "$0")/.."
weights="${TASTETRACE_ENCODER:-../TasteTrace_Training/results/teacher59/encoder.pt}"
if [[ ! -f "$weights" ]]; then
    echo "Set TASTETRACE_ENCODER to the teacher59 inference checkpoint (encoder.pt)." >&2
    exit 1
fi
mkdir -p .build
if [[ ! -x .build/model-env/bin/python ]]; then
    "${PYTHON:-python3.11}" -m venv .build/model-env
fi
python=.build/model-env/bin/python
"$python" -m pip install -r Model/requirements.txt

"$python" Model/export.py "$weights"
