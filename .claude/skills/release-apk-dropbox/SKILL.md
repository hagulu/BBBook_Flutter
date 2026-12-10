---
name: release-apk-dropbox
description: 릴리즈 APK를 빌드하고 Dropbox 임시저장 폴더로 강제 복사해 달라는 요청 시 사용
---

# 릴리즈 APK Dropbox 복사

명시적 요청 시에만, 프로젝트 루트에서 실행한다. 빌드가 길어 `timeout` 600000ms 또는 백그라운드로 돌린다.

```bash
bash scripts/build_release_apk.sh && \
cp -f build/app/outputs/flutter-apk/app-release.apk \
  "/Users/hagulu/Library/CloudStorage/Dropbox/임시저장/app-release_$(date +%Y%m%d_%H%M%S).apk"
```

- 빌드 성공 시에만 복사(`&&`), 같은 이름은 확인 없이 덮어쓴다.
- 성공: 복사 경로와 크기(빌드 출력의 `✓ Built ... (NN.NMB)` 기준)를 한 줄로 알린다. Dropbox 폴더는 읽기 권한이 없으니 조회하지 않고, `cp`가 오류 없이 끝나면 성공으로 본다.
- 실패: 에러 내용만 간단히 보고하고 해결 시도는 하지 않는다.
- 금지: `flutter run`·에뮬레이터/디바이스 구동, Dropbox 폴더의 다른 파일 삭제·수정.
