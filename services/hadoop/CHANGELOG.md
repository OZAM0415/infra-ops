# Hadoop 이미지 변경 이력

## base

### 1.0.0

- Apache Hadoop `3.5.0`을 기반으로 `denny415/ozam-platform:hadoop-base-1.0.0`을 정의한다.
- 직접 참조하는 부모 이미지는 `docker.io/apache/hadoop:3.5.0`이며, `linux/amd64` 매니페스트의 다이제스트는 `sha256:46980ea1653eb3453d9cf43c4b7cb69c4729e19612d4902da0372d11e11a7a12`다. [Docker Hub 이미지 상세](https://hub.docker.com/layers/apache/hadoop/3.5.0/images/sha256-46980ea1653eb3453d9cf43c4b7cb69c4729e19612d4902da0372d11e11a7a12)
- 설정과 로그를 살펴볼 때 쓰는 `vim`과 네트워크 인터페이스 및 리스닝 포트를 확인하는 `net-tools`를 추가한다.
- 기본 실행 사용자 `hadoop`과 부모 이미지의 `ENTRYPOINT`를 유지한다.

Docker Buildx가 설치된 환경에서 저장소 루트로 이동해 다음 명령을 실행한다.

```sh
./scripts/build.sh hadoop --base-version 3.5.0 --custom-version 1.0.0
```

위 부모 태그는 Docker Hub에서 `linux/amd64`로 제공된다. 빌더의 기본 플랫폼이 다르면 `linux/amd64`를 지원하는 빌더에서 `--platform linux/amd64`를 추가한다.
