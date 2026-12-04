# Spark 이미지 변경 이력

## base

### 1.0.0

- Apache Spark `4.3.0`을 기반으로 `denny415/ozam-platform:spark-base-1.0.0`을 정의한다.
- 직접 참조하는 부모 이미지는 `docker.io/library/spark:4.3.0-scala2.13-java25-python3-r-ubuntu`다. `linux/amd64`와 `linux/arm64/v8`을 포함하는 이미지 인덱스의 다이제스트는 `sha256:e8878155dd3fd675598795ed34c3e751f8b2fef0f07de29b299764d283bb4705`다. [Docker Hub 태그](https://hub.docker.com/_/spark/tags?name=4.3.0-scala2.13-java25-python3-r-ubuntu)
- 설정과 로그를 살펴보는 `vim`, Python 가상 환경을 만드는 `python3-venv`, 권한이 부여된 운영 명령을 실행하는 `sudo`를 추가한다.
- 기존 `PATH`에 `/opt/spark/bin`과 `/opt/spark/sbin`을 추가한다. 기본 실행 사용자 `spark`와 부모 이미지의 `ENTRYPOINT`를 유지한다.

Docker Buildx가 설치된 환경에서 저장소 루트로 이동해 다음 명령을 실행한다.

```sh
./scripts/build.sh spark --base-version 4.3.0-scala2.13-java25-python3-r-ubuntu --custom-version 1.0.0
```
