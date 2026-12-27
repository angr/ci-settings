#!/usr/bin/env bash
# Build the wheels that angr needs in Pyodide
# Usage: build_wheels.sh WORKSPACE [OUT_DIR]
set -euo pipefail

if (($# < 1 || $# > 2)); then
    echo "Usage: $0 WORKSPACE [OUT_DIR]" >&2
    exit 1
fi

workspace="$(cd "$1" && pwd)"
angr_dir="$workspace/angr"
out_dir="${2:-$workspace/wasm-wheels}"
pyodide_version="${PYODIDE_VERSION:-314.0.8}"
xbuildenv_path="${PYODIDE_XBUILDENV_PATH:-$workspace/.pyodide-xbuildenv}"
build_dir="${ANGR_WASM_BUILD_DIR:-$workspace/.angr-wasm-build}"
log_dir="$build_dir/logs"

pyodide_build=(uvx --python 3.14 --from 'pyodide-build[resolve]')
pyodide=("${pyodide_build[@]}" pyodide)
pip=(uvx --python 3.14 pip)

# Print the angr-pinned version of a package on Emscripten
pinned_version() {
    uv run --no-project --with packaging python - "$angr_dir/pyproject.toml" "$1" <<'PY'
import sys
import tomllib

from packaging.requirements import Requirement

with open(sys.argv[1], "rb") as f:
    requirements = map(Requirement, tomllib.load(f)["project"]["dependencies"])
env = {"sys_platform": "emscripten", "platform_system": "Emscripten"}
(pin,) = (r for r in requirements if r.name == sys.argv[2] and (r.marker is None or r.marker.evaluate(env)))
print(str(pin.specifier).removeprefix("=="))
PY
}

# Run the given functions in parallel, and print the log of each failed function
run_parallel() {
    local name status=0
    local -A pids=()
    for name in "$@"; do
        "$name" >"$log_dir/$name.log" 2>&1 &
        pids[$name]=$!
    done
    for name in "$@"; do
        if ! wait "${pids[$name]}"; then
            echo "$name failed:" >&2
            cat "$log_dir/$name.log" >&2
            status=1
        fi
    done
    return "$status"
}

build_wheel() {
    "${pyodide[@]}" build "$1" --xbuildenv-path "$xbuildenv_path" --outdir "$out_dir"
}

# We build pyvex, archinfo, and cle from the workspace. We build the angr-pinned release of a package if the workspace
# does not have this package.
build_pyvex() {
    if [[ ! -d "$workspace/pyvex" ]]; then
        build_wheel "pyvex==$(pinned_version pyvex)"
        return
    fi
    if [[ -e "$workspace/pyvex/.git" ]]; then
        git -C "$workspace/pyvex" submodule update --init --recursive
    fi
    build_wheel "$workspace/pyvex"
}

build_capstone() { build_wheel "capstone==$(pinned_version capstone)"; }
build_pydemumble() { build_wheel 'pydemumble==0.1.3'; }

build_pure_python() {
    local package
    for package in archinfo cle; do
        if [[ -d "$workspace/$package" ]]; then
            uv build --wheel --out-dir "$out_dir" "$workspace/$package"
        else
            "${pip[@]}" wheel --no-deps --wheel-dir "$out_dir" "$package==$(pinned_version "$package")"
        fi
    done
    "${pip[@]}" wheel --no-deps --wheel-dir "$out_dir" 'mulpyplexer==0.09' 'arpy==1.1.1'
}

download_wheels() {
    "${pip[@]}" download --no-deps --only-binary :all: --dest "$out_dir" \
        --python-version 3.14 --platform "pyemscripten_${platform_version}_wasm32" \
        "z3-solver==$(pinned_version z3-solver)" "pypcode==$(pinned_version pypcode)"
}

build_angr() {
    # The source tree may have host-built native extensions from an editable install, so we build a copy of the source
    # tree
    local source_dir="$build_dir/angr"
    rm -rf "$source_dir"
    mkdir -p "$source_dir"
    if [[ -e "$angr_dir/.git" ]]; then
        git -C "$angr_dir" ls-files -z --cached --others --exclude-standard |
            tar -C "$angr_dir" --null --files-from=- --ignore-failed-read -cf - | tar -C "$source_dir" -xf -
    else
        cp -a "$angr_dir/." "$source_dir"
    fi

    rm -rf "$build_dir/site-packages"
    uvx --python 3.14 python -m zipfile -e "$out_dir"/pyvex-*_wasm32.whl "$build_dir/site-packages"
    uvx --python 3.14 python -m zipfile -e "$out_dir"/z3_solver-*_wasm32.whl "$build_dir/site-packages"

    (
        cd "$source_dir"
        rustup target add wasm32-unknown-emscripten
        # CMake finds the headers of the host Python, so we give CMake the headers of Pyodide
        export SKBUILD_CMAKE_ARGS="-DPYVEX_DIR=$build_dir/site-packages/pyvex;-DPython_INCLUDE_DIR=$python_include_dir"
        export Z3_LIBRARY_PATH_OVERRIDE="$build_dir/site-packages/z3/lib"
        export CARGO_TARGET_DIR="$build_dir/target"
        # The generated protobuf code does not work with a protobuf that is older than the protobuf of grpcio-tools.
        # We use the oldest grpcio-tools that the pyproject.toml of angr allows, so that the generated code works with
        # the protobuf of Pyodide.
        # Remember to update the grpcio-tools version if the pyproject.toml of angr requires a newer grpcio-tools.
        # We do not isolate the build, because an isolated build installs the host builds of pyvex and z3-solver.
        "${pyodide_build[@]}" --with 'setuptools>=77' --with setuptools-rust --with 'scikit-build-core[setuptools]>=1.1' \
            --with 'nanobind>=3.1.0' --with 'cmake>=4' --with ninja --with 'grpcio-tools==1.80.0' \
            --with 'protobuf>=6.31.1,<7' \
            pyodide build . --xbuildenv-path "$xbuildenv_path" --no-isolation --skip-dependency-check --outdir "$out_dir"
    )
}

if [[ ! -f "$angr_dir/pyproject.toml" ]]; then
    echo "$angr_dir is not an angr source tree" >&2
    exit 1
fi

mkdir -p "$out_dir" "$log_dir"
out_dir="$(cd "$out_dir" && pwd)"
rm -f "$out_dir"/*.whl

export PYODIDE_XBUILDENV_PATH="$xbuildenv_path"
"${pyodide[@]}" xbuildenv install "$pyodide_version" --path "$xbuildenv_path"
emscripten_version="$("${pyodide[@]}" config get emscripten_version)"
platform_version="$("${pyodide[@]}" config get pyemscripten_platform_version)"
python_include_dir="$("${pyodide[@]}" config get python_include_dir)"
"${pyodide[@]}" xbuildenv install-emscripten --version "$emscripten_version" --path "$xbuildenv_path"
export EMSDK_QUIET=1
# shellcheck disable=SC1090,SC1091
source "$xbuildenv_path/$pyodide_version/emsdk/emsdk_env.sh"

run_parallel build_pyvex build_capstone build_pydemumble build_pure_python download_wheels
build_angr
