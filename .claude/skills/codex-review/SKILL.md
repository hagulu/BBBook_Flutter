---
name: codex-review
description: 코덱스에게 코드 리뷰를 받고 그 결과를 바로 반영해 달라고 요청받았을 때 사용 (예: "코덱스 리뷰 받아서 고쳐줘")
---

1. 대상 저장소에서 코덱스 리뷰를 백그라운드로 실행하고 끝날 때까지 기다린다.
   ```bash
   cd <대상 저장소> && node ~/.claude/plugins/marketplaces/openai-codex/plugins/codex/scripts/codex-companion.mjs review --scope working-tree
   ```
   - 커밋 안 된 변경이 없으면 `--scope working-tree` 대신 `--base <비교할 브랜치나 커밋>`을 쓴다. 무엇과 비교할지 불분명하면 물어본다.
   - 특정 관점으로 보라는 요청이면 `review` 대신 `adversarial-review`를 쓰고 끝에 그 내용을 붙인다.
   - 실행에 실패하면 직접 리뷰로 대신하지 말고 오류를 알려준다.
2. 지적마다 코드로 확인하고 타당한 것만 바로 고친다. 동작이나 설계가 크게 바뀌는 것은 고치지 말고 물어본다.
3. 저장소 `CLAUDE.md`의 기준대로 빌드나 테스트를 확인한다. 기준이 없으면 프로젝트의 기본 빌드로 확인한다. 커밋은 요청받았을 때만 한다.
4. 결과는 지적별로 `반영 / 미반영 / 확인 필요`와 이유를 짧게 정리해 알려준다. 문서로 저장하지 않는다.
