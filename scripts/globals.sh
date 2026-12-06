#!/bin/sh
# One-time setup: the global packages scripts/coverage.sh needs.
set -ex

dart pub global activate coverage
dart pub global activate cobertura
dart pub global activate junitreport
