#!/bin/bash
# Build from a pinned upstream checkout. No training recordings are needed.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
if [[ ! -x .build/model-env/bin/python ]]; then
    "${PYTHON:-python3.11}" -m venv .build/model-env
fi
python=.build/model-env/bin/python
"$python" -m pip install -r Model/requirements.txt

release="${IMUDINO_DIR:-.build/IMUDINO-Release}"
if [[ -z "${IMUDINO_DIR:-}" ]]; then
    mkdir -p "$release"
    rev=9b5fb632429d603e18dba80e7af5bf35ba71994b
    for file in imudino.py model_factory.py LICENSE; do
        curl --fail --location --retry 2 "https://raw.githubusercontent.com/Cambrian-yzt/IMUDINO-Release/$rev/$file" -o "$release/$file"
    done
    if [[ ! -f "$release/imudino.pt" ]]; then
        curl --fail --location --retry 2 https://huggingface.co/Octopus1/IMUDINO/resolve/main/imudino.pt -o "$release/imudino.pt.part"
        mv "$release/imudino.pt.part" "$release/imudino.pt"
    fi
fi
(
    cd "$release"
    shasum -a 256 -c <<'HASHES'
756967b4a71d6397ee19afd4c7a34dafff1dfb40b5c1ba957a69296bdde6e39d  imudino.py
e53b366509ef3050aa1f743617bb7fa95f7eb430a5274e68de82ab5a5c867e4c  model_factory.py
HASHES
)
"$python" Model/export.py "$release"
