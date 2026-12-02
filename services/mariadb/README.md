# MariaDB

Docker Compose로 MariaDB를 실행한다. 처음 시작할 때 빈 데이터 볼륨에 `root` 계정, 지정한 데이터베이스, 해당 데이터베이스에 권한을 가진 일반 계정을 생성한다. 기본 계정과 데이터베이스 이름은 `appuser`와 `appdb`다.

## 설정

Docker Engine과 Docker Compose가 필요하다. 저장소 루트에서 서비스 디렉터리로 이동하고, `.env`가 처음 필요할 때 예제 파일을 복사한다.

```sh
cd services/mariadb
(umask 077 && cp -n .env.example .env)
```

`.env`에 `MARIADB_ROOT_PASSWORD`와 `MARIADB_PASSWORD`를 서로 다른 값으로 입력한다. 호스트의 3306 포트를 이미 사용 중이면 `MARIADB_PORT`를 바꾼다. `.env`는 로컬에서 관리한다.

## 이미지 빌드 및 실행

`Dockerfile`은 기본값으로 공식 `mariadb:13.1.2` 이미지에 `vim`과 `net-tools`(`netstat`, `ifconfig`)를 설치한다. 기본 이미지에는 `ss`와 `ip`도 포함되어 있다. 빌드 환경은 APT 저장소에 접속할 수 있어야 한다.

Docker Buildx가 설치되어 있으면 저장소 루트에서 공용 빌드 스크립트를 실행할 수 있다. 스크립트는 DB용 `.env` 없이 동작한다. `--base-version`은 공식 MariaDB 이미지 태그를 선택하고, `--custom-version`은 이 저장소에서 만든 이미지의 릴리스 버전을 지정한다.

```sh
# 로컬 빌드
./scripts/build.sh mariadb --base-version 13.1.2 --custom-version 1.0.0

# Docker Hub에 게시 (사전 로그인 및 저장소 쓰기 권한 필요)
./scripts/build.sh mariadb --base-version 13.1.2 --custom-version 1.0.0 --platform linux/amd64 --push

# 태그, 저장소, 캐시 옵션 확인
./scripts/build.sh --help
```

`--platform linux/amd64,linux/arm64`처럼 여러 플랫폼을 지정하려면 해당 플랫폼을 지원하는 Buildx 빌더와 `--push`가 필요하다.

`--custom-version 1.1.1`의 결과 태그는 `mariadb-base-1.1.1`이다. 기본 이미지 정보와 자체 버전은 `docker image inspect`의 `org.opencontainers.image.base.name`과 `org.opencontainers.image.version` 라벨에서 확인할 수 있다. [OCI 이미지 메타데이터 명세](https://github.com/opencontainers/image-spec/blob/main/annotations.md)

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

## 접속 및 중지

서비스 디렉터리에서 다음 명령을 실행하고 `.env`에 설정한 비밀번호를 프롬프트에 입력한다.

```sh
# root는 컨테이너 안에서 Unix 소켓으로 접속
docker compose exec mariadb mariadb -u root -p

# 일반 계정은 호스트에서 접속 (MariaDB 클라이언트 필요)
mariadb -h 127.0.0.1 -P 3306 -u appuser -p appdb

# 데이터 볼륨을 유지한 채 중지
docker compose stop
```

일반 계정 접속 예시는 `.env`의 포트, 계정, DB 이름에 맞춰 사용한다. 호스트 포트는 `127.0.0.1`에만 바인딩한다.

데이터는 `mariadb-data` 볼륨에 저장된다. 초기 계정과 DB 설정은 볼륨이 비어 있을 때 적용된다. 초기화 이후 계정이나 비밀번호를 바꾸려면 SQL로 변경한다.
