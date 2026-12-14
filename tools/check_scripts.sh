#!/bin/bash
# Compile every GDScript file with autoloads registered; prints errors only.
cd "$(dirname "$0")/.."
timeout 300 godot --headless -s tools/check_all.gd 2>&1 | grep -E "SCRIPT ERROR|Parse Error|at: GDScript|FAILED|checked"
