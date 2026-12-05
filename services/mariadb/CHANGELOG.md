# MariaDB 이미지 변경 이력

## base

### 1.0.0

- 직접 참조하는 부모 이미지는 MariaDB `13.1.2` 공식 이미지인 `docker.io/library/mariadb:13.1.2`다.
- 커스텀 이미지 태그는 `denny415/ozam-platform:mariadb-base-1.0.0`이며, Docker Compose의 기본 이미지로 사용한다.
- 설정과 로그를 살펴보는 `vim`과 네트워크 인터페이스 및 리스닝 포트를 확인하는 `net-tools`를 추가한다.

Docker Buildx가 설치된 환경에서 저장소 루트로 이동해 다음 명령을 실행한다.

```sh
./scripts/build.sh mariadb --image standalone \
  --base-version 13.1.2 --custom-version 1.0.0 --tag mariadb-base-1.0.0
```

## galera

### 1.0.0

- 직접 참조하는 부모 이미지는 공식 MariaDB `docker.io/library/mariadb:13.1.2`다. 부모 이미지의 Galera 라이브러리와 rsync SST를 사용한다.
- 새 이미지 태그는 `denny415/ozam-platform:mariadb-galera-1.0.0`이다. 노드별 Galera 설정, 명시적 Bootstrap, 신규 및 기존 노드 Join, wsrep 기반 헬스체크를 지원한다.
- AMD64 이미지 빌드와 실행 방법은 [MariaDB README의 Galera 절차](README.md#galera)를 참고한다.
