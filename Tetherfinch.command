#!/bin/bash
set -eu
cd "$(dirname "$0")"
make direct
exec open build/direct/Tetherfinch.app
