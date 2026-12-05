# Orchestrator 이미지

Orchestrator는 Go 기반 작업 관리 시스템이다. Manager와 Agent에 각각 이미지가 있으며, 현재 소스는 HTTP 서버, `GET /healthz`, SIGTERM 종료를 제공한다. [Orchestrator 소스 저장소](https://github.com/OZAM0415/Orchestrator)

| 이미지 | 빌드 패키지 | 컨테이너 기본 수신 주소 |
| --- | --- | --- |
| `orchestrator-manager` | `./cmd/manager` | `0.0.0.0:8080` |
| `orchestrator-agent` | `./cmd/agent` | `0.0.0.0:8091` |

공식 `golang:1.24.13-bookworm`을 다이제스트로 고정해 Go 1.24 모듈을 빌드한다. 먼저 `go.mod`와 선택적인 `go.sum`으로 의존성 계층을 만든다. 각 바이너리는 `TARGETOS`와 `TARGETARCH`에 맞게 CGO 없이 컴파일한다. 최종 `scratch` 이미지에는 바이너리만 있으며 UID/GID `65532:65532`로 실행한다. 이 런타임에는 셸, 패키지 관리자와 CA 인증서 번들이 없다.

## 이미지 빌드

저장소 루트에서 실행한다. Intel 서버용이면 `linux/amd64`, ARM64 서버 또는 Apple Silicon의 네이티브 Docker 실행용이면 `linux/arm64`를 사용한다.

```sh
./build.sh orchestrator --image manager \
  --source https://github.com/OZAM0415/Orchestrator.git --ref main \
  --custom-version dev --platform linux/amd64

./build.sh orchestrator --image agent \
  --source https://github.com/OZAM0415/Orchestrator.git --ref main \
  --custom-version dev --platform linux/amd64
```

두 이미지가 같은 소스를 사용해야 하면 `--ref`에 같은 전체 커밋 SHA를 지정한다. 로컬에서 현재 작업 파일을 검증할 때는 `--source "../Orchestrator"`를 사용하고 `--ref`를 생략한다. `--custom-version local-test`를 사용하면 로컬 검증 이미지를 별도 태그로 보관할 수 있다.

```sh
docker image inspect denny415/ozam-platform:orchestrator-manager-dev \
  --format '{{.Os}}/{{.Architecture}} {{.Size}} {{json .Config.Labels}}'
docker image inspect denny415/ozam-platform:orchestrator-agent-dev \
  --format '{{.Os}}/{{.Architecture}} {{.Size}} {{json .Config.Labels}}'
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
