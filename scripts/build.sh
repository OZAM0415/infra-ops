#!/usr/bin/env bash
[ -n "${BASH_VERSION:-}" ] || exec bash "$0" "$@"
set -euo pipefail

usage() {
    cat <<'EOF'
사용법: build.sh NAME (--custom-version VERSION | --tag TAG) [옵션]
        build.sh --list

  --image NAME          services 또는 applications의 images/NAME 선택
  --source PATH|URL     애플리케이션의 로컬 소스 디렉터리 또는 Git URL
  --ref REF             Git 브랜치, 태그 또는 커밋 (기본값 원격 기본 브랜치)
  --custom-version VER  커스텀 릴리스 버전 (--version과 동일)
  --base-version VER    Dockerfile의 BASE_IMAGE_VERSION 지정
  --repository NAME     대상 이미지 저장소 (기본값 denny415/ozam-platform)
  --tag TAG             결과 이미지 태그 직접 지정
  --build-arg KEY=VALUE Dockerfile의 ARG 값 지정 (반복 가능)
  --platform PLATFORM   대상 플랫폼 (기본값 Docker 빌더의 플랫폼)
  --no-cache            빌드 캐시 사용 생략
  --push                빌드 결과를 레지스트리에 업로드 (기본값 로컬 저장)
  --list                빌드 가능한 서비스와 애플리케이션 이미지 목록 출력
  -h, --help            도움말 출력

기본 빌드 컨텍스트는 선택한 Dockerfile이 있는 디렉터리다.
애플리케이션에는 --source가 필요하며 로컬 소스에는 --ref를 사용할 수 없다.
기본 태그는 NAME-VARIANT-VERSION 형식이며, 기본 variant는 base다.
값을 받는 옵션은 --custom-version=1.1.1 형식도 지원한다.
여러 플랫폼은 콤마로 구분하고 --push를 함께 지정한다.
EOF
}

fail() {
    printf '오류: %s\n' "$1" >&2
    exit 2
}

valid_name() {
    [[ $1 =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]
}

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    usage
    exit 0
fi

repo_dir=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
if [[ ${1:-} == --list ]]; then
    [[ $# -eq 1 ]] || fail "--list는 단독으로 사용하세요."
    for project_kind in services applications; do
        for project_dir in "$repo_dir/$project_kind"/*; do
            service=${project_dir##*/}
            valid_name "$service" || continue
            if [[ -d $repo_dir/services/$service && -d $repo_dir/applications/$service ]]; then
                fail "services와 applications에 동일한 이름이 있습니다. $service"
            fi
            if [[ -f "$project_dir/Dockerfile" ]]; then
                printf '%s\n' "$service"
            fi
            for image_dir in "$project_dir"/images/*; do
                image_name=${image_dir##*/}
                if [[ -f "$image_dir/Dockerfile" ]] && valid_name "$image_name"; then
                    printf '%s --image %s\n' "$service" "$image_name"
                fi
            done
        done
    done
    exit 0
fi

service=${1:-}
valid_name "$service" || fail "서비스 또는 애플리케이션 이름을 지정하세요. (도움말 --help)"
shift

image_name=
source_input=
source_ref_input=
base_version=
custom_version=
base_arg_set=false
repository=denny415/ozam-platform
tag=
platform=
output=--load
build_args=(buildx build)

while [[ $# -gt 0 ]]; do
    option=${1%%=*}
    case "$option" in
        --image|--source|--ref|--base-version|--custom-version|--version|--repository|--tag|--platform|--build-arg)
            if [[ $1 == *=* ]]; then
                value=${1#*=}
                shift
            else
                [[ -n ${2:-} && $2 != -* ]] || fail "$option 옵션에 값이 필요합니다."
                value=$2
                shift 2
            fi
            [[ -n $value ]] || fail "$option 옵션에 값이 필요합니다."
            case "$option" in
                --image)
                    valid_name "$value" || fail "유효한 이미지 디렉터리 이름을 지정하세요."
                    image_name=$value
                    ;;
                --source) source_input=$value ;;
                --ref) source_ref_input=$value ;;
                --base-version) base_version=$value ;;
                --custom-version|--version) custom_version=$value ;;
                --repository) repository=$value ;;
                --tag) tag=$value ;;
                --platform) platform=$value ;;
                --build-arg)
                    [[ $value =~ ^[a-zA-Z_][a-zA-Z0-9_]*= ]] || fail "--build-arg 값은 KEY=VALUE 형식이어야 합니다."
                    if [[ $value == BASE_IMAGE_VERSION=* ]]; then
                        base_arg_set=true
                    fi
                    build_args+=(--build-arg "$value")
                    ;;
            esac
            ;;
        *)
            case "$1" in
                --no-cache) build_args+=(--no-cache); shift ;;
                --push) output=--push; shift ;;
                -h|--help) usage; exit 0 ;;
                *) fail "알 수 없는 옵션입니다. $1 (도움말 --help)" ;;
            esac
            ;;
    esac
done

[[ -n $custom_version || -n $tag ]] || fail "--custom-version 또는 --tag를 지정하세요."
if [[ -n $base_version ]]; then
    [[ -n $custom_version ]] || fail "--base-version에는 --custom-version이 필요합니다."
    [[ $base_arg_set == false ]] || fail "--base-version과 --build-arg BASE_IMAGE_VERSION은 함께 사용할 수 없습니다."
fi
if [[ $platform == *,* && $output == --load ]]; then
    fail "여러 플랫폼을 빌드하려면 --push가 필요합니다."
fi

project_kind=services
if [[ -d $repo_dir/applications/$service ]]; then
    [[ ! -d $repo_dir/services/$service ]] ||
        fail "services와 applications에 동일한 이름이 있습니다. $service"
    project_kind=applications
fi
context_path="$project_kind/$service"
if [[ -n $image_name ]]; then
    context_path+="/images/$image_name"
fi
[[ -f "$repo_dir/$context_path/Dockerfile" ]] || fail "$context_path/Dockerfile 파일을 찾을 수 없습니다. (목록 --list)"
if [[ -n $base_version ]]; then
    build_args+=(--build-arg "BASE_IMAGE_VERSION=$base_version")
fi
if [[ -n $custom_version ]]; then
    build_args+=(--label "org.opencontainers.image.version=$custom_version")
fi

printf '%s\n' "$custom_version"
image="$repository:${tag:-$service-${image_name:-base}-$custom_version}"

if [[ -n $platform ]]; then
    build_args+=(--platform "$platform")
fi

if [[ $project_kind == services ]]; then
    [[ -z $source_input && -z $source_ref_input ]] ||
        fail '--source와 --ref는 애플리케이션 이미지에서 사용할 수 있습니다.'
    printf '%s\n' "$image"
    echo docker "${build_args[@]}" "$output" --tag "$image" "$repo_dir/$context_path"
    exec docker "${build_args[@]}" "$output" --tag "$image" "$repo_dir/$context_path"
fi

[[ -n $source_input ]] || fail '애플리케이션을 빌드하려면 --source를 지정하세요.'
[[ -z $base_version ]] || fail '애플리케이션 베이스 이미지는 Dockerfile에서 지정합니다. --base-version은 서비스 이미지에 사용하세요.'

temp_root=$(CDPATH='' cd -- "${TMPDIR:-/tmp}" && pwd -P) || fail '임시 디렉터리 경로를 열 수 없습니다.'
if [[ -d $source_input ]]; then
    local_tree=$(CDPATH='' cd -- "$source_input" && pwd -P) || fail '로컬 소스 디렉터리를 열 수 없습니다.'
    [[ $temp_root != "$local_tree" && $temp_root != "${local_tree%/}/"* ]] ||
        fail 'TMPDIR은 원본 소스 디렉터리 밖을 가리켜야 합니다.'
fi
workspace=$(mktemp -d "${temp_root%/}/infra-ops-source.XXXXXXXX") || fail '임시 소스 디렉터리를 만들 수 없습니다.'
trap 'rm -rf -- "$workspace"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
# shellcheck source=scripts/source.sh
. "$repo_dir/scripts/source.sh"
prepare_source "$source_input" "$source_ref_input" "$workspace"

build_args+=(--build-context "app_source=$workspace/context"
    --label "org.opencontainers.image.title=$service-${image_name:-base}"
    --label "io.ozam.source.kind=$source_kind")
if [[ -n $source_url ]]; then
    build_args+=(--label "org.opencontainers.image.source=$source_url")
fi
if [[ -n $source_ref ]]; then
    build_args+=(--label "io.ozam.source.ref=$source_ref")
fi
if [[ -n $source_dirty ]]; then
    build_args+=(--label "io.ozam.source.dirty=$source_dirty")
fi
if [[ -n $source_revision ]]; then
    if [[ $source_dirty == true ]]; then
        build_args+=(--label "io.ozam.source.base-revision=$source_revision")
        printf '로컬 변경 포함 (기준 커밋 %s)\n' "$source_revision"
    else
        build_args+=(--label "org.opencontainers.image.revision=$source_revision")
        printf '소스 커밋 %s\n' "$source_revision"
    fi
fi
printf '%s\n' "$image"
docker "${build_args[@]}" "$output" --tag "$image" "$repo_dir/$context_path"
