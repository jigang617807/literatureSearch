#!/usr/bin/env bash
set -euo pipefail

cd /d/literatureSearch

eval "$(conda shell.bash hook)"
conda activate deep-research

export SSL_CERT_FILE="D:/Anaconda3/envs/deep-research/Library/ssl/cacert.pem"
export REQUESTS_CA_BUNDLE="D:/Anaconda3/envs/deep-research/Library/ssl/cacert.pem"

python server.py
