#!/usr/bin/env bash
# Sourced by build.sh. A caller-created workspace owns all temporary files.

safe_source_url() {
    local url=$1 endpoint host remote_path
    local host_pattern='[A-Za-z0-9][A-Za-z0-9.-]*'
    local path_pattern='[A-Za-z0-9._~+/-]+'
    local user_pattern='[A-Za-z0-9._-]+'

    if [[ $url =~ ^https://$host_pattern(:[0-9]+)?/$path_pattern$ ]]; then
        printf '%s\n' "$url"
    elif [[ $url =~ ^ssh://($user_pattern@)?$host_pattern(:[0-9]+)?/$path_pattern$ ]]; then
        endpoint=${url#ssh://}
        printf 'ssh://%s\n' "${endpoint#*@}"
    elif [[ $url =~ ^$user_pattern@$host_pattern:$path_pattern$ ]]; then
        endpoint=${url#*@}
        host=${endpoint%%:*}
        remote_path=${endpoint#*:}
        printf 'ssh://%s/%s\n' "$host" "${remote_path#/}"
    else
        return 1
    fi
}

checkout_source_ref() {
    local checkout=$1 ref=$2 branch='' tag='' expected_sha checked_out
    if [[ -z $ref || $ref == HEAD ]]; then
        source_ref=$(git -C "$checkout" symbolic-ref --short refs/remotes/origin/HEAD) ||
            fail '원격 저장소의 기본 브랜치를 확인할 수 없습니다.'
        source_ref=${source_ref#origin/}
        source_revision=$(git -C "$checkout" rev-parse --verify 'refs/remotes/origin/HEAD^{commit}' 2>/dev/null) ||
            fail '원격 저장소의 기본 브랜치에 커밋이 없습니다.'
    elif [[ $ref =~ ^([[:xdigit:]]{40}|[[:xdigit:]]{64})$ ]]; then
        source_ref=$ref
        expected_sha=$(printf '%s' "$ref" | tr 'A-F' 'a-f')
        source_revision=$(git -C "$checkout" rev-parse --verify --quiet "$expected_sha^{commit}" 2>/dev/null) || source_revision=
        if [[ $source_revision != "$expected_sha" ]] &&
            GIT_TERMINAL_PROMPT=0 git -C "$checkout" fetch --quiet origin "$expected_sha" >/dev/null 2>&1; then
            source_revision=$(git -C "$checkout" rev-parse --verify --quiet 'FETCH_HEAD^{commit}') || source_revision=
        fi
        [[ $source_revision == "$expected_sha" ]] || fail '지정한 Git ref의 커밋 SHA를 가져올 수 없습니다.'
    else
        git check-ref-format --allow-onelevel "$ref" >/dev/null 2>&1 || fail '유효한 Git ref를 지정하세요.'
        source_ref=$ref
        case "$ref" in
            refs/heads/*)
                branch=$(git -C "$checkout" rev-parse --verify --quiet "refs/remotes/origin/${ref#refs/heads/}^{commit}") || branch=
                ;;
            refs/tags/*)
                tag=$(git -C "$checkout" rev-parse --verify --quiet "$ref^{commit}") || tag=
                ;;
            *)
                branch=$(git -C "$checkout" rev-parse --verify --quiet "refs/remotes/origin/$ref^{commit}") || branch=
                tag=$(git -C "$checkout" rev-parse --verify --quiet "refs/tags/$ref^{commit}") || tag=
                ;;
        esac
        if [[ -n $branch && -n $tag && $branch != "$tag" ]]; then
            fail '같은 이름의 브랜치와 태그가 있습니다. refs/heads/ 또는 refs/tags/로 구분하세요.'
        fi
        source_revision=${branch:-$tag}
        if [[ -z $source_revision && $ref =~ ^[[:xdigit:]]{7,63}$ ]]; then
            source_revision=$(git -C "$checkout" rev-parse --verify --quiet "$ref^{commit}") || source_revision=
        fi
        [[ -n $source_revision ]] || fail '지정한 Git ref를 찾을 수 없습니다. 브랜치, 태그 또는 커밋을 확인하세요.'
    fi
    git -C "$checkout" checkout --quiet --detach "$source_revision" >/dev/null 2>&1 ||
        fail '지정한 Git 커밋을 체크아웃할 수 없습니다.'
    checked_out=$(git -C "$checkout" rev-parse --verify HEAD 2>/dev/null) ||
        fail '체크아웃한 Git 커밋을 확인할 수 없습니다.'
    [[ $checked_out == "$source_revision" ]] || fail '체크아웃 결과가 지정한 Git 커밋과 다릅니다.'
}

copy_source_tree() {
    local tree=$1 workspace=$2 git_tree=$3 pattern entry path
    local -a archive=(tar -cf - -C "$tree") artifact_names
    local artifact_dirs='build|dist|bin|out|tmp|target'
    # Ignore common machine-local and sensitive files in either source mode.
    for pattern in .git .hg .svn '.env' '.env.*' '*.env' '*.env.*' .envrc \
        .ssh .aws .kube .docker .netrc .gitconfig .git-credentials .npmrc .pypirc .pgpass .htpasswd \
        credentials.json credentials.yaml credentials.yml secrets.json secrets.yaml secrets.yml secrets \
        password.txt token.txt '*.key' '*.pem' '*.p12' '*.pfx' id_rsa id_dsa id_ed25519 id_ecdsa \
        .idea .vscode .DS_Store '*.iml' logs '*.log' '*.log.*' '*.tmp' '*.swp' '*~' \
        .cache node_modules __pycache__ .venv .pytest_cache .mypy_cache .ruff_cache; do
        archive+=(--exclude="$pattern")
    done

    if [[ $git_tree == true ]]; then
        git --no-optional-locks -C "$tree" ls-files -t --cached --others --exclude-standard -z > "$workspace/git-paths" ||
            fail 'Git 소스 파일 목록을 읽을 수 없습니다.'
        # Respect working-tree deletions. A directory entry from Git is a submodule.
        while IFS= read -r -d '' entry; do
            path=${entry:2}
            if [[ $entry == '? '* && $path =~ ^($artifact_dirs)/ ]]; then continue; fi
            if [[ -L $tree/$path || -f $tree/$path ]]; then printf './%s\0' "$path"; fi
        done < "$workspace/git-paths" > "$workspace/files"
        archive+=(--no-recursion --null -T "$workspace/files")
    else
        IFS='|' read -r -a artifact_names <<< "$artifact_dirs"
        for pattern in "${artifact_names[@]}"; do
            if [[ -d $tree/$pattern ]]; then archive+=(--exclude="./$pattern"); fi
        done
        archive+=(.)
    fi

    mkdir -- "$workspace/context" || fail '임시 Build Context를 만들 수 없습니다.'
    "${archive[@]}" | tar -xf - -C "$workspace/context" ||
        fail '소스 파일을 임시 Build Context로 복사할 수 없습니다.'
}

# The caller reads the source metadata after this function returns.
# shellcheck disable=SC2034
prepare_source() {
    local input=$1 ref=$2 workspace=$3 tree top origin status index_flags git_tree=false
    source_url=
    source_revision=
    source_ref=
    source_dirty=
    if [[ -d $input ]]; then
        [[ -z $ref ]] || fail '로컬 --source는 현재 작업 파일을 사용합니다. --ref는 Git URL과 함께 지정하세요.'
        tree=$(CDPATH='' cd -- "$input" && pwd -P) || fail '로컬 소스 디렉터리를 열 수 없습니다.'
        source_kind=directory
        if top=$(git --no-optional-locks -C "$tree" rev-parse --show-toplevel 2>/dev/null) &&
            [[ $(CDPATH='' cd -- "$top" && pwd -P) == "$tree" ]]; then
            git_tree=true
            source_kind=local-git
            origin=$(git -C "$tree" config --get remote.origin.url) || origin=
            source_url=$(safe_source_url "$origin") || source_url=
            source_revision=$(git -C "$tree" rev-parse --verify HEAD 2>/dev/null) || source_revision=
            status=$(git --no-optional-locks -C "$tree" -c core.fsmonitor=false status --porcelain=v1 --untracked-files=normal) ||
                fail '로컬 Git 작업 트리 상태를 확인할 수 없습니다.'
            index_flags=$(git --no-optional-locks -C "$tree" ls-files -v) ||
                fail '로컬 Git 인덱스 상태를 확인할 수 없습니다.'
            source_dirty=false
            # These flags can hide changed or missing files from git status.
            if [[ -n $status || $index_flags =~ (^|$'\n')[a-zS][[:space:]] ]]; then
                source_dirty=true
            fi
        fi
    else
        if [[ $input != *://* && $input != *@*:* ]]; then
            fail '로컬 소스 디렉터리를 찾을 수 없습니다. 경로를 확인하세요.'
        fi
        source_url=$(safe_source_url "$input") ||
            fail '유효한 Git URL을 지정하세요. HTTPS 또는 SSH URL에 인증 정보를 넣지 마세요.'
        source_kind=git
        source_dirty=false
        git_tree=true
        tree="$workspace/checkout"
        GIT_TERMINAL_PROMPT=0 git clone --quiet --no-checkout -- "$input" "$tree" >/dev/null 2>&1 ||
            fail 'Git 저장소를 가져올 수 없습니다. URL, 네트워크, 호스트 Git 인증을 확인하세요.'
        checkout_source_ref "$tree" "$ref"
    fi

    copy_source_tree "$tree" "$workspace" "$git_tree"
}
