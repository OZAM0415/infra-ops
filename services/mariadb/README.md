# MariaDB

[Standalone](#standalone)은 단일 MariaDB를 실행하고, [Galera](#galera)는 여러 VM에서 같은 이미지로 MariaDB 클러스터를 구성한다.

## 디렉터리 구조

| 경로 | 역할 |
| --- | --- |
| `images/standalone/` | Standalone 이미지의 Dockerfile과 빌드 컨텍스트 |
| `images/galera/` | Galera 이미지의 Dockerfile, 빌드 컨텍스트, 공통 설정 `conf.d/` |
| `images/galera/scripts/` | 컨테이너 Entrypoint, 헬스체크와 Bootstrap 초기화 스크립트 |
| `deploy/standalone/`, `deploy/galera/` | 실행용 Compose 구성과 환경변수 예제 |
| `tests/galera/` | 로컬 Galera 통합 테스트 |
| `CHANGELOG.md` | 이미지별 릴리스 이력 |

## Standalone

Docker Compose로 MariaDB를 실행한다. 처음 시작할 때 빈 데이터 볼륨에 `root` 계정, 지정한 데이터베이스, 해당 데이터베이스에 권한을 가진 일반 계정을 생성한다. 기본 계정과 데이터베이스 이름은 `appuser`와 `appdb`다.

### 설정

Docker Engine과 Docker Compose가 필요하다. 저장소 루트에서 Standalone 배포 디렉터리로 이동하고, `.env`가 처음 필요할 때 예제 파일을 복사한다.

```sh
cd services/mariadb/deploy/standalone
(umask 077 && cp -n .env.example .env)
```

`.env`에 `MARIADB_ROOT_PASSWORD`와 `MARIADB_PASSWORD`를 서로 다른 값으로 입력한다. 호스트의 3306 포트를 이미 사용 중이면 `MARIADB_PORT`를 바꾼다. `.env`는 로컬에서 관리한다.

기존 배포를 새 경로에서 실행할 때는 이전 `services/mariadb/.env`를 `deploy/standalone/.env`로 옮겨 같은 설정을 사용한다.

### 이미지 빌드 및 실행

[Standalone Dockerfile](images/standalone/Dockerfile)은 기본값으로 공식 `mariadb:13.1.2` 이미지에 `vim`과 `net-tools`(`netstat`, `ifconfig`)를 설치한다. 기본 이미지에는 `ss`와 `ip`도 포함되어 있다. 빌드 환경은 APT 저장소에 접속할 수 있어야 한다.

Docker Buildx가 설치되어 있으면 저장소 루트에서 공용 빌드 스크립트를 실행할 수 있다. 스크립트는 DB용 `.env` 없이 동작한다. `--base-version`은 공식 MariaDB 이미지 태그를 선택하고, `--custom-version`은 이 저장소에서 만든 이미지의 릴리스 버전을 지정한다.

```sh
# 로컬 빌드
./scripts/build.sh mariadb --image standalone \
  --base-version 13.1.2 --custom-version 1.0.0 --tag mariadb-base-1.0.0

# Docker Hub에 게시 (사전 로그인 및 저장소 쓰기 권한 필요)
./scripts/build.sh mariadb --image standalone \
  --base-version 13.1.2 --custom-version 1.0.0 --tag mariadb-base-1.0.0 --platform linux/amd64 --push

# 태그, 저장소, 캐시 옵션 확인
./scripts/build.sh --help
```

`--platform linux/amd64,linux/arm64`처럼 여러 플랫폼을 지정하려면 해당 플랫폼을 지원하는 Buildx 빌더와 `--push`가 필요하다.

`--image standalone`의 자동 태그는 `mariadb-standalone-<version>`이다. 기존 배포 태그를 사용하려면 `--custom-version 1.1.1 --tag mariadb-base-1.1.1`처럼 `--tag`를 함께 지정한다. 기본 이미지 정보와 자체 버전은 `docker image inspect`의 `org.opencontainers.image.base.name`과 `org.opencontainers.image.version` 라벨에서 확인할 수 있다. [OCI 이미지 메타데이터 명세](https://github.com/opencontainers/image-spec/blob/main/annotations.md)

Compose의 기본값은 `denny415/ozam-platform:mariadb-base-1.0.0`이다. `.env`에서 `MARIADB_BASE_VERSION`과 `MARIADB_CUSTOM_VERSION`을 각각 바꿀 수 있다. 결과 이미지 이름을 직접 지정하려면 `MARIADB_IMAGE`를 사용한다.

```sh
docker compose config --quiet
docker compose build
```

기존 11.4 데이터 볼륨을 사용 중이면 새 버전을 시작하기 전에 백업하고 [MariaDB 메이저 버전 업그레이드 절차](https://mariadb.com/docs/server/server-management/install-and-upgrade-mariadb/upgrading/platform-specific-upgrade-guides/upgrading-on-linux/upgrading-between-major-mariadb-versions)를 확인한다.

```sh
docker compose up -d --wait
docker compose ps
```

### 접속 및 중지

Standalone 배포 디렉터리에서 다음 명령을 실행하고 `.env`에 설정한 비밀번호를 프롬프트에 입력한다.

```sh
# root는 컨테이너 안에서 Unix 소켓으로 접속
docker compose exec mariadb mariadb -u root -p

# 일반 계정은 호스트에서 접속 (MariaDB 클라이언트 필요)
mariadb -h 127.0.0.1 -P 3306 -u appuser -p appdb

# 데이터 볼륨을 유지한 채 중지
docker compose stop
```

일반 계정 접속 예시는 `.env`의 포트, 계정, DB 이름에 맞춰 사용한다. 호스트 포트는 `127.0.0.1`에만 바인딩한다.

데이터는 `mariadb-data` 볼륨에 저장된다. Compose의 기본 프로젝트 이름은 `mariadb`이며, 기존 기본 볼륨 `mariadb_mariadb-data`를 사용한다. 이전에 `-p` 또는 `COMPOSE_PROJECT_NAME`으로 프로젝트 이름을 지정했다면 같은 값을 사용한다. 초기 계정과 DB 설정은 볼륨이 비어 있을 때 적용된다. 초기화 이후 계정이나 비밀번호를 바꾸려면 SQL로 변경한다.

## Galera

`denny415/ozam-platform:mariadb-galera-1.0.0`은 공식 `mariadb:13.1.2` 이미지를 바탕으로 여러 VM의 MariaDB 노드에 Galera를 구성한다. 모든 노드에 동일한 이미지를 사용하고 노드 이름과 주소를 환경변수로 지정한다.

### 이미지 빌드

저장소 루트에서 빌드한다. Apple Silicon의 Docker Desktop에서도 AMD64 에뮬레이션이 활성화된 Buildx 빌더로 같은 명령을 사용할 수 있다.

```sh
./scripts/build.sh mariadb --image galera \
  --base-version 13.1.2 --custom-version 1.0.0 --platform linux/amd64
```

Ubuntu 기반 공식 이미지에 `galera-4`, `/usr/lib/libgalera_smm.so`, `rsync`, SST 스크립트와 `socat`이 들어 있다. Dockerfile은 필요한 파일과 명령을 빌드 중 확인한다. 다른 부모 버전으로 바꿀 때는 공식 Entrypoint와 SST 통합 테스트를 다시 확인한다.

### 실행 환경변수

| 변수 | 기본값 | 사용법 |
| --- | --- | --- |
| `GALERA_ENABLED` | `true` | `true` 또는 `false`. `false`면 일반 MariaDB로 실행한다. |
| `GALERA_CLUSTER_NAME` | `galera` | 모든 노드에서 동일한 이름. 영문자, 숫자, 점, 밑줄, 하이픈을 사용할 수 있다. |
| `GALERA_CLUSTER_ADDRESS` | 없음 | 필수. `gcomm://host1,host2,host3` 형식의 비어 있지 않은 피어 목록. 피어에 포트를 붙일 수 있다. |
| `GALERA_NODE_NAME` | 컨테이너 hostname | 노드마다 고유한 이름. 클러스터 이름과 같은 문자 규칙을 적용한다. |
| `GALERA_NODE_ADDRESS` | 없음 | 필수. 다른 노드가 접근할 수 있는 IPv4 주소 또는 DNS 이름. |
| `GALERA_SST_METHOD` | `rsync` | `rsync` 또는 `rsync_wan`. 모든 노드에서 동일하게 설정한다. |

공식 `MARIADB_ROOT_PASSWORD`, `MARIADB_ROOT_PASSWORD_FILE`, `MARIADB_DATABASE`, `MARIADB_USER`, `MARIADB_PASSWORD`, `MARIADB_PASSWORD_FILE`은 공식 Entrypoint가 처리한다. 최초 Bootstrap과 일반 MariaDB 초기화에서 사용하며, 신규 Join에는 전달할 필요가 없다. 이미 초기화된 데이터 볼륨의 기존 계정은 SQL로 바꾼다.

#### 설정과 초기화

공식 이미지의 `/etc/mysql/my.cnf`는 `mariadb.conf.d`에 이어 `conf.d`를 읽는다. `conf.d`에 설치한 include가 `/run/mariadb-galera/node.cnf`를 읽고, 이 파일은 정적 설정을 포함한 뒤 노드별 값을 적용한다. Entrypoint는 런타임 파일을 원자적으로 교체한 뒤, MariaDB가 읽은 실제 wsrep 설정을 확인한다. 다른 설정 파일이나 실행 인자로 Bootstrap을 활성화하거나 피어 주소를 바꾸면 실행을 중단한다. `GALERA_ENABLED=false`로 서버를 실행하면 이 파일을 제거한다. `bash`, `mariadbd --version`, `mariadbd --help` 같은 명령은 공식 Entrypoint에 바로 전달한다.

Bootstrap은 공식 초기화 서버에서 wsrep이 꺼진 상태로 데이터베이스와 계정을 만든다. 신규 Join은 공식 Entrypoint의 초기화 분기만 건너뛰어, 시스템 테이블과 계정까지 기존 노드의 SST로 받는다. 이 분기에서는 빈 볼륨에 대한 `MARIADB_AUTO_UPGRADE`도 끈다. 기존 데이터가 있는 Join 및 일반 MariaDB 실행의 업그레이드 판단은 공식 Entrypoint에 위임한다.

### 3대 VM 배포 예시

| 노드 | IP |
| --- | --- |
| `mariadb-01` | `192.168.34.31` |
| `mariadb-02` | `192.168.34.32` |
| `mariadb-03` | `192.168.34.33` |

각 VM에서 `deploy/galera/`의 `.env.example`을 `.env`로 복사하고, `GALERA_NODE_NAME`과 `GALERA_NODE_ADDRESS`를 해당 VM에 맞춘다. 같은 태그의 이미지를 세 VM에서 사용할 수 있게 준비한다. 각 VM에서 독립적인 로컬 볼륨을 준비한다. 다음 명령을 저장소 루트에서 실행한다.

```sh
cd services/mariadb/deploy/galera
(umask 077 && cp -n .env.example .env)
docker volume create mariadb-galera-data
```

#### 최초 Bootstrap

`mariadb-01`에서만 신규 볼륨으로 실행한다. 예시의 `root_password`, `app_password` 파일은 각각 별도의 값으로 준비하고 컨테이너의 `mysql` 사용자가 읽을 수 있게 권한을 설정한다.

```sh
docker run -d --name mariadb-galera-bootstrap --restart=no --network host \
  --env-file .env \
  --mount type=volume,source=mariadb-galera-data,target=/var/lib/mysql \
  --mount type=bind,source=/etc/ozam/galera-secrets,target=/run/secrets,readonly \
  -e MARIADB_ROOT_PASSWORD_FILE=/run/secrets/root_password \
  -e MARIADB_DATABASE=appdb -e MARIADB_USER=appuser \
  -e MARIADB_PASSWORD_FILE=/run/secrets/app_password \
  denny415/ozam-platform:mariadb-galera-1.0.0 --wsrep-new-cluster

docker inspect --format '{{.State.Health.Status}}' mariadb-galera-bootstrap
```

`--wsrep-new-cluster`는 명시적으로 한 컨테이너에 한 번 전달한다. 기존 데이터 볼륨을 Bootstrap하려면 `grastate.dat`의 `safe_to_bootstrap: 1`이 필요하다. Bootstrap 시도가 기록된 컨테이너를 다시 시작하면 Entrypoint가 종료한다. 초기 설정 오류를 수정한 뒤 다시 시도할 때도 새 컨테이너를 만들고 볼륨 상태를 먼저 확인한다.

#### Join과 일반 실행 전환

[Galera Compose](deploy/galera/compose.yaml)를 사용한다. Bootstrap 노드가 `healthy`가 되면 `mariadb-02`, 이어서 `mariadb-03`에서 실행한다. Join은 SST를 수행하고, 이미 데이터가 있는 노드는 Galera가 판단한 경우 IST를 사용한다.

```sh
docker compose up -d --wait --wait-timeout 180
```

두 Join 노드가 모두 `Primary`, `Synced`가 된 뒤 `mariadb-01`의 Bootstrap 컨테이너를 일반 Compose 실행으로 교체한다. 아래 명령은 같은 볼륨을 다시 사용한다.

```sh
docker stop --time 60 mariadb-galera-bootstrap
docker rm mariadb-galera-bootstrap
docker compose up -d --wait --wait-timeout 180
```

컨테이너 재생성 시에도 기존 볼륨 이름을 유지한다. 여러 노드가 하나의 데이터 볼륨을 공유하면 안 된다. 일반 실행을 재시작할 때는 `docker compose restart mariadb`를 한 노드씩 실행하고 다음 노드로 넘어가기 전에 상태를 확인한다.

#### 네트워크

| 포트 | 용도 |
| --- | --- |
| `3306/TCP` | SQL 클라이언트 |
| `4444/TCP` | SST |
| `4567/TCP, UDP` | Galera 복제 및 멤버십 |
| `4568/TCP` | IST |

예시는 Linux VM의 Host Network를 사용한다. Bridge Network도 사용할 수 있다. 같은 브리지에서는 노드별 컨테이너 DNS 이름을 사용할 수 있다. VM을 가로지르는 브리지 구성에서는 광고하는 주소까지 노드 간 연결이 가능하도록 포트를 매핑하고 SST와 IST 연결을 확인한다. 노드 간 포트는 클러스터 노드의 사설 네트워크에만 허용한다. 기본 `rsync` SST는 전송을 암호화하지 않으며, SST 중 donor가 읽기 잠금으로 쓰기를 일시 중단할 수 있다.

### 상태 확인과 전체 클러스터 복구

Docker 헬스체크는 로컬 Unix 소켓으로 `Primary`, `Synced`, `wsrep_ready=ON`, `wsrep_connected=ON`을 모두 확인한다. `galera_healthcheck@localhost`는 새 Bootstrap 시 한 번 생성되며 OS의 `mysql` 사용자로만 인증한다. SST는 이 DB 계정을 복제한다. 일반 MariaDB 모드는 공식 `healthcheck.sh`를 사용한다.

```sh
docker compose exec -u mysql mariadb /usr/local/bin/galera-healthcheck.sh
docker compose exec -u mysql mariadb mariadb --protocol=socket -u galera_healthcheck -e "
  SHOW GLOBAL STATUS WHERE Variable_name IN
  ('wsrep_cluster_status', 'wsrep_local_state_comment', 'wsrep_ready',
   'wsrep_connected', 'wsrep_cluster_size');"
```

`wsrep_cluster_size`는 참여 노드 수를 눈으로 확인하는 지표다. 두 노드만 남아도 해당 노드가 Primary Component의 Synced 멤버라면 정상이다.

- 전체를 계획 종료할 때는 노드를 순서대로 중지하고 마지막으로 정상 종료한 노드를 기록한다. 재시작 시 살아 있는 Primary Component가 없는지 확인하고, 마지막 노드의 `safe_to_bootstrap: 1`을 확인한 다음 해당 노드 한 대에서만 명시적으로 Bootstrap한다. 나머지 노드는 일반 Join으로 시작한다.
- 전체가 비정상 종료했다면 모든 노드의 자동 재시작을 중지해 동시 기동을 막고 데이터 볼륨을 보존한다. 각 볼륨의 `grastate.dat`에서 클러스터 UUID와 `seqno`를 확인한다. `seqno=-1`인 경우 MariaDB가 완전히 중지된 상태에서 노드별로 공식 문서의 `mariadbd --wsrep-recover` 절차를 실행한다. 복구 위치와 UUID를 비교하여 가장 앞선 노드를 확인해야 한다. 상태가 모두 `safe_to_bootstrap: 0`이면 이미지가 Bootstrap을 거부하므로, 운영자가 전체 노드의 위치와 격리 상태를 검증한 뒤 공식 수동 복구 절차를 따른다. [MariaDB quorum 복구 절차](https://mariadb.com/docs/galera-cluster/high-availability/resetting-the-quorum-cluster-bootstrap)

### 제한 사항 및 검증

- SST 지원 범위는 `rsync`, `rsync_wan`이다. 주소는 IPv4와 DNS 이름을 지원한다.
- Galera 모드에서는 `/etc/mysql/conf.d`의 이미지 include와 쓰기 가능한 `/run/mariadb-galera`를 유지한다. 서버의 Galera 설정을 중복 정의하거나 전체 설정 디렉터리를 바인드 마운트하면 이미지가 생성한 구성을 덮어쓸 수 있다. Galera 모드에서 `--no-defaults`와 `--defaults-*` 파일 선택 옵션은 사용할 수 없다. MariaDB의 `--socket`을 바꾸면 Galera 헬스체크도 같은 소켓을 사용한다.
- 초기화 스크립트를 추가할 때는 `/docker-entrypoint-initdb.d`에 파일 단위로 마운트해 이미지의 헬스체크 초기화 파일을 보존한다. 기존 Galera 클러스터에 이미지를 도입할 경우 기존 Primary에서 [헬스체크 초기화 스크립트](images/galera/scripts/init-healthcheck.sh)의 SQL을 적용해야 이 이미지의 헬스체크가 정상 동작한다. 직접 SQL 클라이언트로 접속할 때는 서버와 같은 소켓 경로를 지정한다.
- 로컬 통합 테스트는 이름이 고유한 내부 브리지 네트워크와 테스트 볼륨을 생성한다. 이미지 빌드가 끝난 뒤 저장소 루트에서 다음을 실행한다.

```sh
bash services/mariadb/tests/galera/integration.sh
bash services/mariadb/tests/galera/integration.sh denny415/ozam-platform:mariadb-galera-1.0.0 rsync_wan
```

### 참고 자료

- [공식 MariaDB 13.1.2 Dockerfile](https://github.com/MariaDB/mariadb-docker/blob/611d3f9542fb72c990ade3d07117053a021f6f34/13.1/Dockerfile), [Entrypoint](https://github.com/MariaDB/mariadb-docker/blob/611d3f9542fb72c990ade3d07117053a021f6f34/13.1/docker-entrypoint.sh), [healthcheck.sh](https://github.com/MariaDB/mariadb-docker/blob/611d3f9542fb72c990ade3d07117053a021f6f34/13.1/healthcheck.sh)
- [MariaDB 13.1.2 rsync SST 소스](https://github.com/MariaDB/server/blob/mariadb-13.1.2/scripts/wsrep_sst_rsync.sh), [Galera 필수 설정](https://mariadb.com/docs/galera-cluster/galera-management/configuration/configuring-mariadb-galera-cluster)
- [Bitnami Galera 컨테이너](https://github.com/bitnami/containers/blob/main/bitnami/mariadb-galera/README.md), [Bitnami Galera Helm Chart](https://github.com/bitnami/charts/tree/main/bitnami/mariadb-galera)
