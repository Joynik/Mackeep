#!/bin/sh
export TEST_TEMPLATES=1
exec "$(dirname "$0")/round-trip.sh" "$@"
