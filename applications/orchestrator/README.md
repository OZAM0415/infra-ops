# Orchestrator 이미지

Orchestrator는 Go 기반 작업 관리 시스템이다. Manager와 Agent에 각각 이미지가 있으며, 현재 소스는 HTTP 서버, `GET /healthz`, SIGTERM 종료를 제공한다. [Orchestrator 소스 저장소](https://github.com/OZAM0415/Orchestrator)

| 이미지 | 빌드 패키지 | 용도 |
| --- | --- | --- |
| `orchestrator-manager` | `./cmd/manager` | Manager HTTP 서버 (`0.0.0.0:8080`) |
| `orchestrator-agent` | `./cmd/agent` | Agent HTTP 서버 (`0.0.0.0:8091`) |
| `orchestrator-store-test` | `./cmd/storectl` | State Store 개발 및 검증 |

세 이미지는 `go.mod`의 최소 버전인 Go 1.24.0을 충족하는 `golang:1.24.13-bookworm`을 같은 다이제스트로 고정하고 `GOTOOLCHAIN=local`을 사용한다. Manager와 Agent는 빌드 플랫폼에서 `go.mod`와 선택적인 `go.sum`을 먼저 사용해 의존성 계층을 만든다. 각 바이너리는 `TARGETOS`와 `TARGETARCH`에 맞게 CGO 없이 컴파일한다. 최종 `scratch` 이미지에는 바이너리만 있으며 UID/GID `65532:65532`로 실행한다. 이 런타임에는 셸, 패키지 관리자와 CA 인증서 번들이 없다.

`store-test`는 대상 플랫폼의 Go 도구 체인, C 컴파일러, Bash와 Linux 기본 명령어를 유지한다. `/workspace`에 Orchestrator 소스와 테스트를, `/usr/local/bin/storectl`에 관리 명령을 담는다. 기본 작업 디렉터리는 `/workspace`이고 기본 명령은 `bash`다. [Docker 다중 플랫폼 빌드](https://docs.docker.com/build/building/multi-platform/) · [Go Race Detector 요구사항](https://go.dev/doc/articles/race_detector#Requirements)

## 이미지 빌드

저장소 루트에서 실행한다. `./build.sh --list`에서 세 이미지가 표시된다. Intel 서버용이면 `linux/amd64`, ARM64 서버 또는 Apple Silicon의 네이티브 Docker 실행용이면 `linux/arm64`를 사용한다. State Store 검증에는 PR #55의 병합 커밋 `f281d3e078f542fd369b35750880c3edaa5d6878` 이상을 사용한다. [Orchestrator PR #55](https://github.com/OZAM0415/Orchestrator/pull/55)

```sh
./build.sh orchestrator --image manager \
  --source https://github.com/OZAM0415/Orchestrator.git --ref main \
  --custom-version dev --platform linux/amd64

./build.sh orchestrator --image agent \
  --source https://github.com/OZAM0415/Orchestrator.git --ref main \
  --custom-version dev --platform linux/amd64

./build.sh orchestrator --image store-test \
  --source https://github.com/OZAM0415/Orchestrator.git --ref main \
  --custom-version dev --platform linux/amd64
```

세 이미지의 소스를 맞추려면 `--ref`에 같은 전체 커밋 SHA를 지정한다. Git 태그도 `--ref`로 선택할 수 있다. 로컬 소스는 현재 작업 파일을 사용하므로 `--ref`를 생략한다. 아래 예시는 ARM64 호스트에서 로컬 체크아웃을 시험한다. `--no-cache`로 빌드 계층을 다시 만들 수 있고, `--repository`와 `--tag`로 로컬 이미지 이름을 지정할 수 있다.

```sh
./build.sh orchestrator --image store-test \
  --source "../Orchestrator" --custom-version local-test --platform linux/arm64
```

세 이미지 모두 공용 스크립트가 준비한 `app_source` 컨텍스트를 사용한다. `.git`, `.env`, 알려진 인증 파일과 캐시는 소스 복사 단계에서 필터링한다. `store-test`의 최종 이미지에서는 `.github`와 `.codex`도 제외한다. 로컬 작업 트리에서 필터에 해당하지 않는 미커밋 파일도 이미지에 포함될 수 있다.

```sh
docker image inspect denny415/ozam-platform:orchestrator-manager-dev \
  --format '{{.Os}}/{{.Architecture}} {{.Size}} {{json .Config.Labels}}'
docker image inspect denny415/ozam-platform:orchestrator-agent-dev \
  --format '{{.Os}}/{{.Architecture}} {{.Size}} {{json .Config.Labels}}'
docker image inspect denny415/ozam-platform:orchestrator-store-test-dev \
  --format '{{.Os}}/{{.Architecture}} {{.Config.User}} {{json .Config.Labels}}'
```

원격 이미지는 `org.opencontainers.image.source`와 `org.opencontainers.image.revision`을 확인한다. 미커밋 변경을 포함한 로컬 빌드는 `io.ozam.source.dirty`와 `io.ozam.source.base-revision`을 확인한다. `org.opencontainers.image.version`은 이미지 태그에 쓰인 커스텀 버전이다.

## 컨테이너 실행 및 상태 확인

아래 예시는 호스트의 18080과 18091이 비어 있을 때 사용한다.

```sh
docker run -d --name infra-ops-test-manager -p 127.0.0.1:18080:8080 \
  denny415/ozam-platform:orchestrator-manager-dev
docker run -d --name infra-ops-test-agent -p 127.0.0.1:18091:8091 \
  denny415/ozam-platform:orchestrator-agent-dev

curl -fsS -w 'HTTP %{http_code}\n' http://127.0.0.1:18080/healthz
curl -fsS -w 'HTTP %{http_code}\n' http://127.0.0.1:18091/healthz
```

각 요청은 HTTP 200과 `{"status":"ok"}`를 반환한다. `/healthz`는 각 프로세스의 생존을 확인한다. 컨테이너 내부 포트를 바꾸려면 이미지 이름 뒤에 `-listen 0.0.0.0:18080`을 넣고 Docker 포트 매핑도 맞춘다.

### 정상 종료

```sh
docker stop -t 15 infra-ops-test-manager infra-ops-test-agent
docker inspect --format '{{.Name}} exit={{.State.ExitCode}}' \
  infra-ops-test-manager infra-ops-test-agent
docker logs infra-ops-test-manager
docker logs infra-ops-test-agent
docker rm infra-ops-test-manager infra-ops-test-agent
```

SIGTERM을 받으면 두 프로세스는 기본 10초의 종료 유예 시간으로 HTTP 서버를 정리한다. 평상시 종료는 상태 코드 `0`과 로그의 `shutdown complete`로 확인한다. 기본 포트와 재정의한 포트에서의 응답 및 종료를 한 번에 확인하려면 저장소 루트에서 `bash tests/orchestrator.sh`를 실행한다. 이 테스트는 Docker가 할당한 임시 호스트 포트를 사용한다.

## State Store 검증

### 시험 디렉터리 준비

Linux에서는 Docker 데몬이 실행되는 호스트의 로컬 ext4 경로 중 시험 계정이 소유한 디렉터리를 사용한다. `findmnt`로 파일시스템 종류와 마운트 옵션을 확인한다.

```sh
ext4_parent=/mnt/orchestrator-test
findmnt -T "$ext4_parent" -o TARGET,SOURCE,FSTYPE,OPTIONS
test_dir=$(mktemp -d "$ext4_parent/store.XXXXXXXX")
```

macOS Docker Desktop에서는 파일 공유에 등록된 경로에 시험 디렉터리를 만든다. 아래 명령은 APFS 경로를 확인하는 예다. 이 환경의 결과는 Linux VM을 거쳐 연결된 macOS 파일 공유 경로에 해당한다. [Docker Bind Mount](https://docs.docker.com/engine/storage/bind-mounts/)

```sh
test_dir=$(mktemp -d "$HOME/orchestrator-store.XXXXXXXX")
df -T apfs "$test_dir"
```

`store-test`는 기본 UID/GID `65532:65532`로 실행한다. Bind Mount는 이미지에 생성한 디렉터리를 가리므로 호스트에서 `tmp`와 `results`를 먼저 만들고, 일반 사용자 셸에서 얻은 UID/GID를 `--user`에 전달한다. 기존 시험 디렉터리를 다시 사용할 때는 그 경로의 소유권과 쓰기 권한을 확인한다.

```sh
install -d -m 0700 "$test_dir/tmp" "$test_dir/results"
test_user="$(id -u):$(id -g)"
store_image=denny415/ozam-platform:orchestrator-store-test-dev
```

| 컨테이너 경로 | 내용 |
| --- | --- |
| `/workspace` | 이미지에 포함된 Orchestrator 소스와 테스트 |
| `/test` | 시험용 호스트 Bind Mount와 실행 계정의 `HOME` |
| `/test/tmp` | `TMPDIR` 및 테스트가 만드는 임시 저장소 fixture |
| `/test/results` | 로그와 커버리지 결과 |
| `/test/.cache` | Go 빌드 캐시와 모듈 캐시 |

### Go 테스트 실행

실행할 이미지 태그를 `store_image`에 지정한다. Go 도구 체인과 C 컴파일러는 이미지의 대상 플랫폼에서 실행된다. 해당 아키텍처의 Linux 환경에서 실행한 `go env GOOS GOARCH` 출력과 테스트 결과를 함께 기록한다.

```sh
docker run --rm --user "$test_user" \
  --mount "type=bind,src=$test_dir,dst=/test" "$store_image" bash -euo pipefail -c '
    id
    test "$(id -u)" -ne 0
    stat -f -c "%n %T" /test /test/tmp
    go version
    go env GOOS GOARCH GOTOOLCHAIN
    go vet ./... 2>&1 | tee /test/results/vet.log
    go test -count=1 ./... 2>&1 | tee /test/results/test.log
    go test -count=1 -cover -coverprofile=/test/results/store.cover ./internal/store \
      2>&1 | tee /test/results/cover.log
    CGO_ENABLED=1 go test -race -count=1 ./... 2>&1 | tee /test/results/race.log
    go test -count=1 -v ./internal/store -run "^TestStoreCommitCrashRecovery$" \
      2>&1 | tee /test/results/crash.log
    CGO_ENABLED=1 go test -race -count=30 ./internal/store \
      -run "^(TestRecover|TestLocalAdminApproval|TestStoreApproval)" \
      2>&1 | tee /test/results/store-race.log
  '

ls -l "$test_dir/results"
```

Go 테스트는 종료 시 `t.TempDir()` fixture를 정리한다. 결과 파일과 시험 중 별도로 보관한 데이터는 컨테이너가 `--rm`으로 제거된 뒤에도 `test_dir`에 남는다. 같은 디렉터리를 새 컨테이너에 마운트하면 이전 결과를 다시 확인할 수 있다.

macOS Docker Desktop의 공유 경로에서 Unix 소켓 권한이나 제한적인 `umask`를 사용하는 테스트가 실패할 수 있다. 이 경우 위 `docker run`의 이미지 이름 앞에 다음 옵션을 추가해 `/test/tmp`에 Linux `tmpfs`를 사용한다. 임시 fixture는 컨테이너 종료 시 사라지고, `/test/results`와 별도로 보관한 시험 저장소는 호스트 Bind Mount에 남는다. [Docker tmpfs 마운트](https://docs.docker.com/engine/storage/tmpfs/)

```text
--tmpfs "/test/tmp:rw,exec,mode=0700,uid=$(id -u),gid=$(id -g)"
```

### `storectl` 로컬 관리

```sh
docker run --rm "$store_image" storectl --help
```

서버를 실행하려면 Orchestrator의 `store.Create` API로 초기화한 시험 저장소를 `$test_dir/state`에 준비한다. `storectl serve`는 기존 저장소를 열고 잠금을 유지한다. 서버와 클라이언트는 같은 실행 UID를 사용한다. 관리 소켓은 저장소 디렉터리 밖의 실행 계정 소유 `0700` 디렉터리에 둔다. 다음 예시는 컨테이너의 `/tmp`에 관리 디렉터리를 만든다. [Orchestrator State Store 설계](https://github.com/OZAM0415/Orchestrator/blob/f281d3e078f542fd369b35750880c3edaa5d6878/docs/design/state-store.md#커밋-복구와-로컬-관리)

```sh
store_container=$(docker run --rm -d --user "$test_user" \
  --mount "type=bind,src=$test_dir,dst=/test" "$store_image" bash -ec '
    install -d -m 0700 /tmp/orchestrator-admin
    exec storectl serve -store /test/state -socket /tmp/orchestrator-admin/store.sock
  ')
store_socket=/tmp/orchestrator-admin/store.sock
```

서버가 소켓을 만든 뒤 `diagnose`로 상태를 확인한다.

```sh
docker exec "$store_container" storectl diagnose -socket "$store_socket"
```

진단 결과 복구가 필요한 경우 `recover`를 사용한다. `recover`와 `approve`는 `docker exec -it`로 제어 터미널을 연결하고 운영자가 화면에서 근거를 확인해 직접 응답한다.

```sh
docker exec -it "$store_container" storectl recover -socket "$store_socket"
```

활성화할 때는 새 승인을 받는다. 시험이 끝나면 시험 컨테이너를 종료한다.

```sh
docker exec -it "$store_container" storectl approve -socket "$store_socket"
docker stop "$store_container"
```

### 현재 검증 범위

Docker Desktop에서 `linux/arm64`와 에뮬레이션 환경의 `linux/amd64`로 세 이미지를 빌드하고 실행했다. 두 환경에서 `/test/tmp`에 Linux `tmpfs`를 사용해 전체 Go 및 race 테스트를 통과했다. macOS 공유 경로에서는 커밋 중 SIGKILL 복구와 컨테이너 제거 후 시험 파일 및 결과 보존을 확인했다. 네이티브 Linux ext4 Bind Mount와 운영자가 제어 터미널에서 수행하는 승인 완료 절차는 미검증이다.

Manager의 State Store 연결, Job 접수와 원격 작업 실행, 공개 API 통합 테스트는 Orchestrator의 후속 범위다. 컨테이너 시험에서 확인하는 복구 범위는 프로세스 SIGKILL과 재기동이다. 물리 저장 장치의 전원 차단 내구성은 실제 Linux ext4 장치에서 별도의 수용 시험이 필요하다.
