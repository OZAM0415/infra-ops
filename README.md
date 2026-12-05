# infra-ops

> Infrastructure configuration, service deployment, and operational automation.

컨테이너 기반 인프라의 구성, 서비스 배포, 운영 자동화와 사내 애플리케이션의 이미지 빌드를 관리하는 저장소다.
현재 운영은 Docker와 Docker Compose를 중심으로 하며, 다른 인프라 도구는 필요할 때 도입한다.

## 관리 범위

- Dockerfile, 이미지 빌드 스크립트, Docker Compose 구성, 서비스 설정 파일
- 배포·실행·종료, 초기화·백업·복구, 상태 확인 및 운영 자동화 스크립트
- 인프라 구성과 서비스 운영 문서

애플리케이션 비즈니스 로직과 실제 운영 데이터는 저장소 밖에서 관리한다.

## 디렉터리 구조

| 경로 | 역할 |
| --- | --- |
| `services/<service-name>/` | 서비스 전용 `compose.yaml`, Dockerfile, 설정, 스크립트 및 운영 문서 |
| `services/<service-name>/images/<image-name>/` | 한 서비스가 여러 커스텀 이미지를 빌드할 때 이미지별 Dockerfile과 빌드 파일 |
| `applications/<name>/images/<image-name>/` | 자체 개발한 애플리케이션의 이미지별 Dockerfile과 빌드 파일 |
| `build.sh` | 인프라 및 애플리케이션 이미지의 공용 빌드 CLI |
| `scripts/` | 공용 빌드 구현, 소스 확보 및 운영 스크립트 |
| `tests/` | 공용 빌드와 애플리케이션 이미지 검증 |
| `docs/` | 전체 인프라의 구성과 운영에 관한 문서 |

디렉터리는 필요한 파일을 추가할 때 Git에 포함한다.

## 서비스 구성 방식

독립적으로 배포하는 서비스나 스택마다 디렉터리 하나를 사용한다. 함께 시작하고 운영하는 여러 컨테이너는 한 디렉터리의 `compose.yaml`에 정의한다. 예를 들어 Spark의 master와 worker가 같은 이미지를 쓰고 실행 명령만 다르면 Compose에서 같은 이미지 태그를 참조한다. 빌드 내용이 서로 다른 경우에만 `images/<image-name>/`에 Dockerfile을 나눈다. 공식 이미지로 충분한 MongoDB 같은 서비스는 `compose.yaml`에서 버전을 지정해 사용한다.

## 커스텀 이미지 빌드

Docker Buildx가 설치된 환경에서 저장소 루트의 `./build.sh`를 사용한다. 기존 `./scripts/build.sh`도 같은 CLI를 제공한다. `--list`는 `services/`와 `applications/`의 Dockerfile에서 대상을 찾는다. 두 디렉터리에 같은 이름이 있으면 이름 충돌을 알리고 종료한다.

인프라 이미지는 `services/`의 Dockerfile과 빌드 컨텍스트에서 기존 이미지를 확장한다. 애플리케이션 이미지는 `applications/`의 Dockerfile과 `--source`로 전달한 외부 소스를 사용해 빌드한다.

이미지별 Dockerfile을 선택하려면 `--image <image-name>`을 사용한다. 빌드 인수는 `--build-arg KEY=VALUE`로 전달하며, 전체 옵션은 `./scripts/build.sh --help`로 확인한다.

Dockerfile이 들어 있는 디렉터리가 빌드 컨텍스트다. Compose에서 하위 이미지를 빌드할 때는 `build.context`를 Compose 파일 기준으로 지정한다. 서비스 루트의 Compose는 `./images/<image-name>`을 사용한다. [MariaDB](services/mariadb/README.md)처럼 Compose가 `deploy/<variant>/`에 있으면 `../../images/<image-name>`을 사용한다. 각 빌드 컨텍스트의 `.dockerignore`에 `.env`, 비밀 파일, 운영 데이터를 제외한다. [Docker Compose 빌드 명세](https://docs.docker.com/reference/compose-file/build/)

공용 스크립트는 기본 Dockerfile에 `base` variant를 사용하고, `--image`가 있으면 선택한 이미지 이름을 variant로 사용한다. `--custom-version`은 결과 태그의 버전을, `--base-version`은 Dockerfile의 `BASE_IMAGE_VERSION`을 지정한다.

### 애플리케이션 소스 빌드

```sh
./build.sh orchestrator --image manager \
  --source https://github.com/OZAM0415/Orchestrator.git --ref main \
  --custom-version dev --platform linux/amd64

./build.sh orchestrator --image agent \
  --source '../Orchestrator' --custom-version local-test --platform linux/arm64
```

| 옵션 | 사용법 |
| --- | --- |
| `--image NAME` | 서비스나 애플리케이션의 이미지 선택 |
| `--source PATH\|URL` | 로컬 디렉터리 또는 HTTPS·SSH Git URL. 애플리케이션 빌드에 필요하다. |
| `--ref REF` | Git 브랜치, 태그 또는 커밋 SHA. 생략하면 원격 기본 브랜치를 사용한다. |
| `--custom-version VERSION` | 이미지 고유 버전. Git ref 및 커밋과 별도로 관리한다. |
| `--tag TAG`, `--repository NAME` | 결과 태그 또는 저장소 직접 지정 |
| `--base-version VERSION` | 인프라 Dockerfile의 `BASE_IMAGE_VERSION` 지정. 애플리케이션의 빌더와 런타임은 그 Dockerfile에서 지정한다. |
| `--platform PLATFORM` | 단일 대상 플랫폼 지정. 여러 플랫폼은 기존과 같이 `--push`가 필요하다. |
| `--list`, `--help` | 빌드 대상 및 전체 옵션 확인 |

Git URL에는 `--ref main`, `--ref v0.1.0`, `--ref <커밋-SHA>`를 사용할 수 있다. 태그 예시는 해당 저장소에 태그가 존재할 때 사용한다. 이름이 같은 브랜치와 태그가 다른 커밋을 가리키면 `refs/heads/<이름>` 또는 `refs/tags/<이름>`으로 지정한다. 해석한 커밋은 빌드 출력과 OCI 라벨에서 확인할 수 있다. Git 인증은 호스트 자격 증명 도우미 또는 SSH 설정을 사용한다.

로컬 소스는 현재 작업 파일을 읽으며 미커밋 변경과 Git에서 무시하지 않는 새 파일도 포함한다. 공백이 있는 경로는 따옴표로 감싼다. 로컬 소스는 현재 파일을 사용하므로 `--ref` 지정 시 오류가 난다. 변경된 Git 작업 트리는 `io.ozam.source.dirty=true`와 `io.ozam.source.base-revision`으로 표시한다. 일반 디렉터리는 `io.ozam.source.kind=directory`로 표시한다.

공용 스크립트는 원격 Git 체크아웃과 소스 사본을 `${TMPDIR:-/tmp}` 아래의 고유한 임시 디렉터리에 만든다. `.git`, `.env`, 알려진 인증 파일 유형, 로그, IDE 설정, 캐시와 일반적인 빌드 결과 디렉터리를 제외한 뒤 BuildKit의 `app_source` 컨텍스트로 전달한다. Git 소스는 Git 파일 목록을 사용하므로 무시된 파일이 포함되지 않는다. 정상 종료와 빌드 실패 모두에서 임시 파일을 정리한다.

### 새 애플리케이션 이미지 추가

1. `applications/<name>/images/<image-name>/`에 Dockerfile과 필요한 빌드 파일을 둔다. `--image`로 선택한 디렉터리가 기본 빌드 컨텍스트다.
2. Dockerfile에서 소스 입력을 `COPY --from=app_source`로 사용한다. 컴파일 및 런타임 구성은 이미지별로 지정한다.
3. 서비스 이름은 기존 인프라 서비스 및 애플리케이션과 구별한다. `./build.sh --list`로 탐색을 확인하고 빌드·실행 절차를 애플리케이션 README에 기록한다.

현재 소스 확보는 HTTPS·SSH Git 저장소와 로컬 디렉터리를 지원한다. Git 서브모듈 초기화, Git LFS 전용 다운로드, 외부 Dockerfile 선택과 사설 패키지 의존성의 Docker 인증 주입은 별도 구성이 필요한 범위다. 공용 CLI 검증은 `bash tests/build.sh`로 실행한다. [Orchestrator 이미지 빌드와 실행](applications/orchestrator/README.md)

## 이미지 명명 및 버전 관리

### 명명 규칙

이 저장소에서 릴리스하는 이미지 이름은 `<namespace>/<repository>:<service>-<variant>-<version>` 형식으로 통일한다. `service`는 서비스 이름, `variant`는 이미지 역할, `version`은 자체 이미지 버전이다. Upstream 버전은 태그에서 제외한다. Variant는 `base`, `galera`, `standalone`처럼 실제 역할을 드러내는 이름을 사용하고, `custom`처럼 범위가 넓은 이름은 지양한다.

```text
denny415/ozam-platform:mariadb-base-1.0.0
denny415/ozam-platform:mariadb-galera-1.0.0
denny415/ozam-platform:hadoop-base-1.0.0
denny415/ozam-platform:spark-base-1.0.0
denny415/ozam-platform:orchestrator-manager-dev
denny415/ozam-platform:orchestrator-agent-dev
```

### 버전 증가 기준

자체 이미지 버전은 Semantic Versioning의 `MAJOR.MINOR.PATCH` 형식을 따르며, 이미지별 최초 정식 버전은 `1.0.0`이다. Upstream 버전과 자체 버전은 독립적으로 관리하고, Upstream 변경 수준은 다음 기준에 반영한다. [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html)

| 구분 | 변경 기준 |
| --- | --- |
| `MAJOR` | 하위 호환성이 깨지는 변경 또는 Upstream 메이저 버전 변경 |
| `MINOR` | 호환성을 유지하는 기능 추가 또는 Upstream 마이너 버전 변경 |
| `PATCH` | 버그 수정, 보안 패치 또는 호환성을 유지하는 Upstream 패치 버전 변경 |

Upstream 마이너·패치 변경이라도 하위 호환성이 깨지면 `MAJOR`를 올린다. 여러 변경이 함께 들어가면 가장 높은 변경 수준을 적용한다. 이미 배포한 태그는 덮어쓰거나 재사용할 수 없으며, 이미지 내용이 바뀌면 새 버전을 발급한다.

### 부모 이미지와 변경 이력

Base 이미지와 파생 이미지는 각자 버전을 관리한다. Base 이미지 릴리스는 기존 파생 이미지에 자동으로 반영되지 않는다. 파생 이미지가 새 Base 이미지를 참조하여 배포될 때는 파생 이미지에 미치는 변경 영향에 따라 자체 버전을 올린다.

Dockerfile의 `FROM`에서 직접 참조하는 부모 이미지의 버전을 명시한다. 빌드 인수로 버전을 주입하는 경우 릴리스에 사용한 값도 기록한다. `latest` 같은 가변 태그에 대한 의존은 피하고, 동일한 이미지를 정확히 식별해야 할 때는 Digest를 기록한다.

OCI Image Labels에는 표준 키를 우선 사용한다. `org.opencontainers.image.title`은 이미지 이름, `org.opencontainers.image.version`은 자체 버전, `org.opencontainers.image.source`는 소스 저장소 URL, `org.opencontainers.image.revision`은 소스 리비전을 기록한다. `org.opencontainers.image.base.name`에는 직접 참조하는 부모 이미지의 전체 이름과 버전을, `org.opencontainers.image.base.digest`에는 확인한 부모 이미지 Digest를 기록한다. [OCI 이미지 메타데이터 명세](https://github.com/opencontainers/image-spec/blob/main/annotations.md)

릴리스 변경 이력은 `services/<service-name>/CHANGELOG.md`에 variant별로 기록한다. 자체 버전, 변경 요약, Upstream 버전, 직접 참조한 부모 이미지와 버전, 필요한 경우 Digest를 남긴다.

## 새 서비스 추가

1. `services/<service-name>/`를 만들고 서비스에 필요한 파일을 추가한다. Compose를 사용하면 구성 파일 이름은 `compose.yaml`로 지정한다.
2. 환경변수가 필요하면 `.env.example`에 변수명, 용도, 필수 여부를 적고 공개 가능한 예시 값을 사용한다.
3. 서비스의 `README.md`에 사전 조건, 실행·종료 방법, 상태 확인 방법을 적는다. 백업이나 복구가 필요하면 해당 절차도 기록한다.
4. 문서와 구성을 함께 검토한다. 필요한 변수에 검증용 값을 넣고 Compose 파일이 있는 디렉터리에서 `docker compose config --quiet`를 실행한다.

## 구성 및 운영 원칙

- 서비스 전용 파일은 해당 서비스 디렉터리에 둔다.
- 환경마다 다른 값은 환경변수나 외부 설정으로 주입한다. 구성이나 운영 절차를 바꾸면 관련 문서도 함께 갱신한다.
- 운영 환경에 영향을 주는 명령은 명시적인 승인 후 실행한다. 데이터 삭제, 볼륨 초기화, 서비스 재시작도 승인 범위에 포함되어야 한다.

## 보안 및 민감 정보

- 실제 비밀번호, 토큰, 개인 키, 운영 환경의 `.env` 파일은 저장소 외부에서 관리한다.
- `.env.example`과 설정 템플릿에는 공개 가능한 값이나 설명용 값만 사용한다.
- 커밋 전에 변경 사항에 민감 정보와 운영 데이터가 포함되어 있는지 확인한다.
