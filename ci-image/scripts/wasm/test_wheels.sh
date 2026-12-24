#!/usr/bin/env bash
# Create a Pyodide virtual environment with the wheels from build_wheels.sh, and run smoke_test.py in this environment
# Usage: test_wheels.sh WORKSPACE TEST_BINARY [WHEEL_DIR]
set -euo pipefail

if (($# < 2 || $# > 3)); then
    echo "Usage: $0 WORKSPACE TEST_BINARY [WHEEL_DIR]" >&2
    exit 1
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
workspace="$(cd "$1" && pwd)"
test_binary="$(realpath "$2")"
wheel_dir="$(realpath "${3:-$workspace/wasm-wheels}")"
pyodide_version="${PYODIDE_VERSION:-314.0.8}"
xbuildenv_path="${PYODIDE_XBUILDENV_PATH:-$workspace/.pyodide-xbuildenv}"
venv_dir="${ANGR_WASM_VENV:-$workspace/.angr-wasm-venv}"

export PYODIDE_XBUILDENV_PATH="$xbuildenv_path"
export EMSDK_QUIET=1
# The Python of Pyodide runs on the Node.js of the Emscripten SDK, so we load the environment of the SDK
# shellcheck disable=SC1090,SC1091
source "$xbuildenv_path/$pyodide_version/emsdk/emsdk_env.sh"

pyodide=(uvx --python 3.14 --from 'pyodide-build[resolve]' pyodide)
"${pyodide[@]}" venv --clear "$venv_dir"
# shellcheck disable=SC1091
source "$venv_dir/bin/activate"
cd "$venv_dir"

# A browser uses the protobuf of Pyodide, which may be older than the latest protobuf on PyPI, so we test with the
# protobuf of Pyodide
protobuf_version="$(node -p 'JSON.parse(fs.readFileSync(process.argv[1])).packages.protobuf.version' \
    "$("${pyodide[@]}" config get dist_dir)/pyodide-lock.json")"
python -m pip install "protobuf==$protobuf_version" "$wheel_dir"/*.whl
python "$script_dir/smoke_test.py" "$test_binary"
