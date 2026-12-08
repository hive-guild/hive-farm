#!/bin/sh
cd "$(dirname "$0")/.." || exit 1
lua5.1 tests/run.lua HIVEFarm
