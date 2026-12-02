#!/usr/bin/env bash
[ -n "${BASH_VERSION:-}" ] || exec bash "$0" "$@"
set -euo pipefail

usage() {
    cat <<'EOF'
사용법: build.sh SERVICE (--custom-version VERSION | --tag TAG) [옵션]
        build.sh --list

  --image NAME          services/SERVICE/images/NAME의 Dockerfile 사용
  --custom-version VER  커스텀 릴리스 버전 (--version과 동일)
  --base-version VER    Dockerfile의 BASE_IMAGE_VERSION 지정
  --repository NAME     대상 이미지 저장소 (기본값 denny415/ozam-platform)
  --tag TAG             결과 이미지 태그 직접 지정
  --build-arg KEY=VALUE Dockerfile의 ARG 값 지정 (반복 가능)
  --platform PLATFORM   대상 플랫폼 (기본값 Docker 빌더의 플랫폼)
  --no-cache            빌드 캐시 사용 생략
  --push                빌드 결과를 레지스트리에 업로드 (기본값 로컬 저장)
  --list                빌드 가능한 서비스와 이미지 목록 출력
  -h, --help            도움말 출력

빌드 컨텍스트는 선택한 Dockerfile이 있는 디렉터리다.
기본 태그는 SERVICE-VARIANT-VERSION 형식이며, 기본 variant는 base다.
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

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
if [[ ${1:-} == --list ]]; then
    [[ $# -eq 1 ]] || fail "--list는 단독으로 사용하세요."
    for service_dir in "$repo_dir"/services/*; do
        service=${service_dir##*/}
        valid_name "$service" || continue
        if [[ -f "$service_dir/Dockerfile" ]]; then
            printf '%s\n' "$service"
        fi
        for image_dir in "$service_dir"/images/*; do
            image_name=${image_dir##*/}
            if [[ -f "$image_dir/Dockerfile" ]] && valid_name "$image_name"; then
                printf '%s --image %s\n' "$service" "$image_name"
            fi
        done
    done
    exit 0
fi

service=${1:-}
valid_name "$service" || fail "서비스 디렉터리 이름을 지정하세요. (도움말 --help)"
shift

image_name=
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
        --image|--base-version|--custom-version|--version|--repository|--tag|--platform|--build-arg)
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

context_path="services/$service"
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

echo $custom_version
image="$repository:${tag:-$service-${image_name:-base}-$custom_version}"

if [[ -n $platform ]]; then
    build_args+=(--platform "$platform")
fi

echo $image
echo docker "${build_args[@]}" "$output" --tag "$image" "$repo_dir/$context_path"
exec docker "${build_args[@]}" "$output" --tag "$image" "$repo_dir/$context_path"
