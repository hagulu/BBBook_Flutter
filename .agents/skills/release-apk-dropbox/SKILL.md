---
name: release-apk-dropbox
description: 릴리즈 APK를 빌드하고 Dropbox 임시저장 폴더로 강제 복사해 달라는 요청 시 사용
---

# 릴리즈 APK Dropbox 복사

- 사용자가 요청했을 때만 실행한다.
- 프로젝트 루트(`app/bbbook`)에서 아래 명령을 쉘로 실행한다. 빌드 성공 시에만 복사하며, 파일명 뒤에 날짜·시간(`_YYYYMMDD_HHMMSS`)을 붙이고 같은 파일이 있으면 덮어쓴다.

```bash
bash scripts/build_release_apk.sh && \
cp -f build/app/outputs/flutter-apk/app-release.apk \
  "/Users/hagulu/Library/CloudStorage/Dropbox/임시저장/app-release_$(date +%Y%m%d_%H%M%S).apk"
```

- 성공하면 복사된 파일 경로와 크기를 한 줄로 알린다.
- 실패하면 에러 내용만 보고하고 추가 수정·재시도는 하지 않는다.
