#!/usr/bin/env bash
# Stops all containers. Data volumes are kept, so start-services.sh resumes
# where you left off.
source "$(dirname "$0")/lib/common.sh"

compose --profile tools down
