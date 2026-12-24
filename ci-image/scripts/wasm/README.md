# Wheels for Pyodide

These scripts build and test the wheels that angr needs in [Pyodide](https://pyodide.org). The angr CI runs them for
each pull request, and the release workflow runs them to publish the wheels of angr and pyvex to PyPI.

You need `uv`, `rustup`, and `git`. The scripts download the Pyodide cross-build environment and the Emscripten SDK.

## Build

```console
$ ci-image/scripts/wasm/build_wheels.sh WORKSPACE [OUT_DIR]
```

`WORKSPACE` is a directory that has the angr source tree in `angr`. The script writes the wheels to `OUT_DIR`
(`WORKSPACE/wasm-wheels` by default) and deletes the wheels that are already in `OUT_DIR`.

The script builds the following wheels:

| Wheel | Source |
| --- | --- |
| angr | `WORKSPACE/angr`. |
| pyvex, archinfo, cle | `WORKSPACE/pyvex`, `WORKSPACE/archinfo`, and `WORKSPACE/cle`. If a directory does not exist, the script builds the release that angr pins. |
| capstone, pydemumble, arpy, mulpyplexer | The releases on PyPI, which do not have wheels for Pyodide. |
| z3-solver, pypcode | The wheels for Pyodide on PyPI (not built, only downloaded). |

`concretize_uv_sources.py` clones the revisions of archinfo, cle, and pyvex that `uv sync` installed for an angr
checkout. Use it to build angr with the development versions of these packages:

```console
$ (cd WORKSPACE/angr && uv sync --no-install-project --no-default-groups)
$ uv run --project WORKSPACE/angr --no-sync python ci-image/scripts/wasm/concretize_uv_sources.py WORKSPACE archinfo cle pyvex
```

## Test

```console
$ ci-image/scripts/wasm/test_wheels.sh WORKSPACE TEST_BINARY [WHEEL_DIR]
```

The script installs the wheels in `WHEEL_DIR` (`WORKSPACE/wasm-wheels` by default) into a Pyodide virtual environment
and runs `smoke_test.py` on Node.js. `TEST_BINARY` is `tests/x86_64/fauxware` in
[angr/binaries](https://github.com/angr/binaries). Run `build_wheels.sh` with the same `WORKSPACE` first.

## Environment variables

Both scripts read the following environment variables:

| Variable | Default | Description |
| --- | --- | --- |
| `PYODIDE_VERSION` | `314.0.8` | The Pyodide version to build for. |
| `PYODIDE_XBUILDENV_PATH` | `WORKSPACE/.pyodide-xbuildenv` | The directory of the Pyodide cross-build environment. |
| `ANGR_WASM_BUILD_DIR` | `WORKSPACE/.angr-wasm-build` | The directory of intermediate build files (only `build_wheels.sh`). |
| `ANGR_WASM_VENV` | `WORKSPACE/.angr-wasm-venv` | The Pyodide virtual environment (only `test_wheels.sh`). |
