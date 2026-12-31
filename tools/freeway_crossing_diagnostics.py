"""Shim: re-export the hyphenated tool package for Python importability."""

import importlib.util
import pathlib
import sys

_PKG_DIR = pathlib.Path(__file__).resolve().parent / "freeway-crossing-diagnostics"
_SPEC = importlib.util.spec_from_file_location(
    "freeway_crossing_diagnostics_pkg", _PKG_DIR / "__init__.py"
)
_mod = importlib.util.module_from_spec(_SPEC)
sys.modules[_SPEC.name] = _mod
_SPEC.loader.exec_module(_mod)
sys.modules[__name__] = _mod
# Also expose as the package name
sys.modules["freeway_crossing_diagnostics_pkg"] = _mod