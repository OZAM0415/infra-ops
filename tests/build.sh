#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/docker" "$work/temporary" "$work/local source"
export TMPDIR="$work/temporary" TEST_ARGS="$work/docker-args"
export PATH="$work/docker:$PATH"
export GIT_CONFIG_GLOBAL="$work/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name 'Image build test'
git config --global user.email 'image-build@example.invalid'

cat > "$work/docker/docker" <<'DOCKER'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$@" > "$TEST_ARGS"
for arg; do
    case "$arg" in
        app_source=*)
            context=${arg#app_source=}
            [[ ! -e "$context/.git" && ! -e "$context/.env" && ! -e "$context/config/secret.pem" ]]
            [[ ! -e "$context/cache" && ! -e "$context/dist" && ! -e "$context/ignored.txt" ]]
            printf '%s\n' "$(cat "$context/go.mod")" >> "$TEST_ARGS"
            if [[ -f $context/untracked.txt ]]; then cat "$context/untracked.txt" >> "$TEST_ARGS"; fi
            if [[ -f $context/internal/cache/required.go ]]; then cat "$context/internal/cache/required.go" >> "$TEST_ARGS"; fi
            if [[ -f $context/build/config.go ]]; then cat "$context/build/config.go" >> "$TEST_ARGS"; fi
            ;;
    esac
done
exit "${TEST_DOCKER_EXIT:-0}"
DOCKER
chmod +x "$work/docker/docker"

build() { "$repo/build.sh" "$@"; }

expect_failure() {
    local message=$1 output
    shift
    if output=$(build "$@" 2>&1); then
        printf 'Expected failure: %s\n' "$message" >&2
        return 1
    fi
    [[ $output == *"$message"* && $output != *fixture-password* ]] || {
        printf 'Unexpected error: %s\n' "$output" >&2
        return 1
    }
}

expect_arg() { grep -Fxq -- "$1" "$TEST_ARGS"; }
assert_cleaned() { [[ -z $(find "$TMPDIR" -mindepth 1 -maxdepth 1 -print) ]]; }

build --list > "$work/list"
grep -Fxq 'mariadb --image galera' "$work/list"
grep -Fxq 'orchestrator --image manager' "$work/list"
grep -Fxq 'orchestrator --image agent' "$work/list"
build --help > "$work/help"
grep -q -- '--source' "$work/help"
"$repo/scripts/build.sh" mariadb --image galera --base-version=13.1.2 --version 1.0.0 --platform linux/amd64 --no-cache
expect_arg 'BASE_IMAGE_VERSION=13.1.2'
expect_arg 'denny415/ozam-platform:mariadb-galera-1.0.0'
expect_arg 'linux/amd64'
expect_arg '--no-cache'
expect_failure '--push' mariadb --image galera --custom-version dev --platform linux/amd64,linux/arm64
expect_failure '--source' mariadb --image galera --custom-version dev --source "$work/local source"

local_source="$work/local source"
printf 'module fixture\n' > "$local_source/go.mod"
printf 'ignored.txt\n' > "$local_source/.gitignore"
mkdir -p "$local_source/internal/cache" "$local_source/build"
printf 'package cache\n' > "$local_source/internal/cache/required.go"
printf 'package build\n' > "$local_source/build/config.go"
git -C "$local_source" init -q -b main
git -C "$local_source" add go.mod .gitignore internal build
git -C "$local_source" commit -qm initial
first_revision=$(git -C "$local_source" rev-parse HEAD)
git -C "$local_source" tag v0.1.0
printf 'module fixture/current\n' > "$local_source/go.mod"
git -C "$local_source" commit -qam next
main_revision=$(git -C "$local_source" rev-parse HEAD)
git -C "$local_source" tag "$first_revision" "$main_revision"
remote=https://example.invalid/fixture.git
git config --global url."file://$local_source".insteadOf "$remote"

for ref in main refs/heads/main v0.1.0 refs/tags/v0.1.0 "$first_revision" "refs/tags/$first_revision"; do
    build orchestrator --image manager --source "$remote" --ref "$ref" --custom-version dev
    case "$ref" in
        main|refs/heads/main|"refs/tags/$first_revision")
            expect_arg "org.opencontainers.image.revision=$main_revision"
            expect_arg 'module fixture/current'
            ;;
        *)
            expect_arg "org.opencontainers.image.revision=$first_revision"
            expect_arg 'module fixture'
            ;;
    esac
    expect_arg "org.opencontainers.image.source=$remote"
    assert_cleaned
done
build orchestrator --image agent --source="$remote" --tag local-agent
expect_arg "org.opencontainers.image.revision=$main_revision"
expect_arg 'io.ozam.source.ref=main'
expect_arg 'denny415/ozam-platform:local-agent'

build orchestrator --image manager --source "$local_source" --custom-version clean
expect_arg "org.opencontainers.image.revision=$main_revision"
expect_arg 'io.ozam.source.dirty=false'
expect_arg 'package cache'
expect_arg 'package build'

git -C "$local_source" update-index --assume-unchanged go.mod
printf 'module fixture/hidden-change\n' > "$local_source/go.mod"
[[ -z $(git -C "$local_source" status --porcelain=v1) ]]
build orchestrator --image manager --source "$local_source" --custom-version dirty
expect_arg 'module fixture/hidden-change'
expect_arg 'io.ozam.source.dirty=true'
expect_arg "io.ozam.source.base-revision=$main_revision"
printf 'module fixture/current\n' > "$local_source/go.mod"
git -C "$local_source" update-index --no-assume-unchanged go.mod

mkdir -p "$local_source/config" "$local_source/cache" "$local_source/dist"
touch "$local_source/.env" "$local_source/config/secret.pem" "$local_source/ignored.txt" "$local_source/dist/generated"
printf 'module fixture/dirty\n' > "$local_source/go.mod"
printf 'untracked source\n' > "$local_source/untracked.txt"
before=$(git -C "$local_source" status --porcelain=v1)
mkdir -p "$work/alternate/local source"
printf 'module fixture/wrong-source\n' > "$work/alternate/local source/go.mod"
(
    cd "$work"
    CDPATH="$work/alternate" build orchestrator --image agent --source='local source' --custom-version dirty
)
expect_arg 'module fixture/dirty'
expect_arg 'untracked source'
expect_arg "io.ozam.source.base-revision=$main_revision"
expect_arg 'io.ozam.source.dirty=true'
if grep -Fq 'org.opencontainers.image.revision=' "$TEST_ARGS"; then exit 1; fi
[[ $(git -C "$local_source" status --porcelain=v1) == "$before" ]]
[[ $(cat "$local_source/go.mod") == 'module fixture/dirty' ]]
assert_cleaned

mkdir -p "$work/plain"
printf 'module fixture/plain\n' > "$work/plain/go.mod"
build orchestrator --image agent --source "$work/plain" --custom-version plain
expect_arg 'module fixture/plain'
expect_arg 'io.ozam.source.kind=directory'
assert_cleaned

expect_failure '--source' orchestrator --image manager --custom-version dev
expect_failure '--ref' orchestrator --image manager --source "$local_source" --ref main --custom-version dev
expect_failure '소스 디렉터리' orchestrator --image manager --source "$work/missing" --custom-version dev
expect_failure 'Git URL' orchestrator --image manager --source 'https://user:fixture-password@example.invalid/repo.git' --custom-version dev
expect_failure 'Git ref' orchestrator --image manager --source "$remote" --ref not-found --custom-version dev
assert_cleaned

if TEST_DOCKER_EXIT=47 build orchestrator --image manager --source "$remote" --custom-version dev; then
    exit 1
else
    [[ $? -eq 47 ]]
fi
assert_cleaned

mkdir -p "$work/collision/scripts" "$work/collision/services/orchestrator"
ln -s "$repo/applications" "$work/collision/applications"
cp "$repo/scripts/"*.sh "$work/collision/scripts/"
if "$work/collision/scripts/build.sh" orchestrator --image manager --custom-version dev > "$work/collision.log" 2>&1; then
    exit 1
fi
grep -Fq 'services와 applications' "$work/collision.log"

printf 'PASS: build CLI compatibility, source selection, filtering, labels and cleanup\n'
