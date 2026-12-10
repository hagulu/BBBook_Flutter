---
name: release-apk-dropbox
description: 릴리즈 APK를 빌드하고 Dropbox 임시저장 폴더로 강제 복사해 달라는 요청 시 사용
---

# 릴리즈 APK Dropbox 복사

## 규칙

- 사용자가 릴리즈 APK 빌드·전달을 명시적으로 요청했을 때만 실행한다.
- 프로젝트 루트(`app/bbbook`)에서 `scripts/build_release_apk.sh`를 쉘로 실행한다.
- 빌드가 성공한 경우에만 복사한다. 이전 빌드 파일이 복사되지 않도록 `&&`로 이어서 실행한다.
- 복사 파일명 뒤에 복사 시점의 날짜·시간(`_YYYYMMDD_HHMMSS`)을 붙인다.
- 같은 이름의 파일이 있으면 확인 없이 덮어쓴다(`cp -f`).
- 빌드는 오래 걸리므로 Bash `timeout`을 최대(600000ms)로 두거나 백그라운드로 실행한다.

## 명령

```bash
bash scripts/build_release_apk.sh && \
cp -f build/app/outputs/flutter-apk/app-release.apk \
  "/Users/hagulu/Library/CloudStorage/Dropbox/임시저장/app-release_$(date +%Y%m%d_%H%M%S).apk"
```

- 원본: `build/app/outputs/flutter-apk/app-release.apk`
- 대상: `/Users/hagulu/Library/CloudStorage/Dropbox/임시저장/app-release_YYYYMMDD_HHMMSS.apk` (예: `app-release_20261209_194530.apk`)

## 보고

- 성공: 복사된 파일 경로와 크기를 한 줄로 알린다.

## 에러

- 빌드 또는 복사 실패 시 발생한 에러 내용만 간단히 보고한다.
- 에러를 해결하기 위한 추가 명령어나 수정 작업은 하지 않는다.

## 금지

- `flutter run`, 에뮬레이터/디바이스 구동
- Dropbox 대상 폴더의 다른 파일 삭제·수정
