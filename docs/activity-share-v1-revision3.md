# Activity & Share V1.0 — Revision 3 보존 기록

기능 worktree는 `${FEATURE_WORKTREE}`, 브랜치는 `codex/activity-share-v1`, HEAD는 `3356fd40881a4674872f2250af52b0f4be4450d7`이다. Revision 3 수정은 기능 worktree에 반영되어 있으며 카드 디자인 작업 시작 시 실행용 사본과 Swift 파일의 불일치가 없었다.

카드 디자인 전 복구 지점은 `${PRIVATE_RECOVERY_ROOT}/revision3-before-card-design-20261213`이다. 기능 소스·테스트 23개, tracked diff 및 SHA-256 manifest를 보존했다. 커밋·stash를 생성하지 않았다. Firebase 설정, 인증정보, 이미지, 빌드 산출물과 main의 별도 변경은 복구 파일에서 제외했다.

## Revision 3 구현

- `BibleReaderView.swift`: 말씀 Sheet를 새 컴포넌트로 분리하고 구절 ID로 identity를 부여했다. 기존 기도/필사 콜백을 유지했다.
- `BibleReaderVerseSheet.swift`: 동일 SwiftUI 콘텐츠를 UIHostingController로 측정해 선택 detent에 전달한다. 실제 표시 너비 변경 시 독립 측정을 갱신하며, 높이 변경이 측정 입력으로 되돌아가지 않는다. 새 진입은 콘텐츠 detent, 수동 확장은 large다. 본문 스크롤과 고정 행동 영역을 분리하고 접근성 크기/가용 높이가 작을 때는 행동 영역까지 스크롤한다. 중복 top padding과 NavigationStack 여유 공간을 제거했다. 버튼 폰트·높이·테두리·색상과 원문은 유지했다.
- `GardenTimelineRegression.swift`: 삭제 후 재작성의 3→2→3 집계, 전체 달성 연속 1→0→1, 알림 전달과 UID/날짜별 중복 차단을 추가 검증했다.

## 원인 판정

미리보기의 공유 Alert는 `GardenCelebrationView(preview:)`가 `shareData=nil`로 생성하는 보호 동작이다. 실제 축하는 실제 GardenShareData를 받아 내부 NavigationLink로 공유 화면에 직접 진입한다. 정원 탭으로 강제 이동하지 않는다. Release 프로필에는 DEBUG 미리보기 진입점이 없다.

기존 말씀 Sheet는 콘텐츠와 무관한 medium/large detent, 본문·버튼을 함께 감싼 ScrollView, 수평/수직 padding 뒤 추가된 top padding을 사용했다. 버튼 높이·간격이 늘어났지만 medium 높이는 그대로여서 긴 구절의 저장/공유가 화면 아래로 내려갔다. UIKit UILabel은 장 본문에서만 사용하며 상세 Sheet 본문은 SwiftUI Text라서 이번 잘림의 원인이 아니었다.

간헐적인 자동 large 진입은 당시 재현하지 못했다. 긴 말씀을 직접 확장한 후 욥기 42:4를 다시 선택한 시험에서도 기본 높이로 열렸다. 원래 선택 detent binding 및 새 구절별 초기화가 없었으나 이것만으로 자동 확장의 원인을 확정하지 않았다. 수정본은 명시적 초기 상태와 콘텐츠 우선 스크롤을 사용한다.

기도 삭제 후 재달성의 축하 미표시는 기존 하루 한 번 정책에 따른 동작 A다. `GardenAchievement`가 실제 기록으로 활동/전체 달성 연속을 계산하고, `GardenBloomLedger.claim`은 별도로 `versegarden_bloom_shown_<UID>`의 날짜 배열을 확인한다. 일반 기록 삭제는 이 배열을 지우지 않는다. 새 정상 기도 저장은 완료 전 상태를 캡처하고 기존 아멘 완료 콜백에서 `GardenLocalCompletion.post`를 호출한다. Host는 소유권·오늘 날짜·완료 전환·현재 실제 전체 달성을 확인한 다음 ledger를 claim한다. 이미 표시한 날짜면 ticket을 생성하지 않는다. 미리보기는 ledger를 호출하지 않는다.

| 단계 | 당일 필수 활동 종류 | 일반 연속 | 전체 달성 연속 | 전체 달성 | 날짜 이력 | 완료 이벤트 | 자동 축하 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 최초 세 활동 완료 | 3 | 1일 | 1일 | 참 | 없음→표시됨 | 정상 저장 후 발생 | 표시 |
| 기도 삭제 | 2 | 1일 | 0일 | 거짓 | 유지 | 새 완료 이벤트 없음 | 미표시 |
| 기도 재작성 | 3 | 1일 | 1일 | 참 | 유지 | 저장/아멘 콜백 경로에서 발생 | ledger가 차단 |

위 수치는 과거 기록이 없는 별도 Revision 3 검증 계정의 경우다. 재달성마다 표시하는 정책으로 바꾸려면 ledger 정책과 완료 전환 정책, 삭제/동기화/재실행 회귀 검사를 함께 변경해야 한다. 이번에는 변경하지 않았다.

## 당시 검증한 범위

- Revision 3 최종 Debug/Release 빌드 성공, Garden 회귀 검사 성공.
- A/B와 분리된 `VerseGarden Revision3 Verification` Simulator와 전용 계정에서 일반 성경의 한글 본문을 붙여넣어 정확도 100%를 충족하고 필사 저장, QT 저장, 아멘 기도 저장을 실행했다. 자모 조합 입력을 검증한 것은 아니다.
- 실제 자동 축하 표시 → 공유 카드 직접 진입 → 카드 스와이프 → 배경/비율 변경 후 카드 유지 → 이미지 저장 → 시스템 공유 시트 → 축하 복귀 → 닫기 복귀를 확인했다. 최초 사진 권한을 허용한 후 저장 버튼을 다시 눌러 성공 안내를 확인했다.
- 전용 계정 기도를 삭제해 정원 총 기록 3→2, 전체 달성 연속 1→0을 확인했다. 다시 기도 완료 후 총 기록 3, 전체 달성 연속 1로 복원됐으며 자동 축하는 반복되지 않았다. 런타임 알림 로그 자체를 수집한 것은 아니며 알림 전달은 소스 경로와 독립 자동 테스트로 검증했다.
- 수정 전 시편 1:3·2:12·욥기 42:3의 하단 버튼 문제를 재현했다. 수정 후 시편 1:3·2:12 및 매우 짧은 살전 5:16에서 본문/저작권/네 버튼이 보이는 것을 확인했다. 그 뒤 개발자의 새 요청에 따라 반복 UI 자동화를 중단했다.
- 욥기 42:3·42:4 수정 후 비교, 매우 긴 본문 스크롤, 작은 기기와 최대 Dynamic Type, 수정 후 모든 상세 버튼의 반복 검증은 이 자동화에서 완료하지 않았다. 이후 개발자가 말씀 상세 Sheet와 버튼을 승인한 상태를 보존한다.

당시 증거와 빌드 로그는 Git 밖 `${PRIVATE_BUILD_ARTIFACTS}/revision3`에 있다. 이미지를 Git 후보에 포함하지 않는다. 실제 QA A/B를 초기화하지 않았고 별도 검증 계정의 기록만 생성·삭제·재작성했다. 운영 Firebase, main, commit/merge/push/배포는 변경하지 않았다.
