# Folder names a build or an install makes again. mac-backup leaves them out of every backup
# and never looks in them for repos to bundle; mac-slop reads them to know which repos with no
# remote mac-backup keeps off this Mac.
readonly REBUILDABLE=(node_modules .venv __pycache__ .ruff_cache .pytest_cache .mypy_cache .next .turbo
  .gradle .build DerivedData .cache Caches)
