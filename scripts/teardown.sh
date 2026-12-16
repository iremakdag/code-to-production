#!/usr/bin/env bash
# Deletes the local kind cluster and everything in it (images in GHCR and the Git repo are untouched).
set -euo pipefail
kind delete cluster --name code-to-production
