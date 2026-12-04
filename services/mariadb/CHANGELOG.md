# MariaDB 이미지 변경 이력

## base

### 1.0.0

- 직접 참조하는 부모 이미지는 MariaDB `13.1.2` 공식 이미지인 `docker.io/library/mariadb:13.1.2`다.
- 커스텀 이미지 태그는 `denny415/ozam-platform:mariadb-base-1.0.0`이며, Docker Compose의 기본 이미지로 사용한다.
- 설정과 로그를 살펴보는 `vim`과 네트워크 인터페이스 및 리스닝 포트를 확인하는 `net-tools`를 추가한다.

Docker Buildx가 설치된 환경에서 저장소 루트로 이동해 다음 명령을 실행한다.

```sh
./scripts/build.sh mariadb --base-version 13.1.2 --custom-version 1.0.0
```
