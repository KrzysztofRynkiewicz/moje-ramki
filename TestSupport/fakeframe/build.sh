#!/bin/bash
# Builds the stand-in frames from unframeo's test packages, which Go only lets
# code inside that project import. Prints the path of the finished program.
set -euo pipefail
cd "$(dirname "$0")"

commit=4c5815eb314e1fde80805724b7bf7db506bc24b5
source=.work/unframeo
if [ ! -d "$source" ]; then
    git clone -q https://github.com/borje/unframeo "$source" >&2
fi
git -C "$source" checkout -q "$commit"
mkdir -p "$source/cmd/fakeframe"
cp main.go "$source/cmd/fakeframe/main.go"
cp fixture.go "$source/internal/sdg/sdgtest/fixture.go"
(cd "$source" && go build -o ../fakeframe ./cmd/fakeframe) >&2
echo "$PWD/.work/fakeframe"
