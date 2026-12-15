# Activity & Share V1.0 — Final Freeze

개발자가 Post-Merge QA Fix 이후 13개 수동 QA 항목을 승인했다. 앱 완전 종료/아이콘 실행, Simulator 재시작 인증 복원, 기존 기록·플랜 보존, 최초 사진 권한 허용/거부·복구, 공유 화면 유지와 저장 성공 Alert가 승인 범위에 포함된다. 기능과 디자인을 최종 동결하며 추가 기능·디자인 변경은 없다.

## Commit boundaries and dependencies

1. App 인증 관찰: onReceive의 재구독 UID replay 대신 onChange(initial:true)를 사용한다. 기존 미커밋 수정이지만 세션 동기화 안정화와 관련 있으므로 독립 커밋으로 포함한다.
2. 사용자 앱 화면 유지: 이미 해결된 같은 계정 프로필은 foreground refresh/실패 동안 유지한다. RootTabView를 제거하지 않아 공유 상태가 유지된다. 새 세션/계정 변경은 이전 프로필을 지운다. 프로필 Store·루트 조건·회귀 테스트를 한 묶음으로 포함한다.
3. QA 초기화: LocalQA build metadata로 연결 대상을 고정한다. 공용 parser/bootstrap/guard/scheme/build settings/example/tests를 포함하고 실제 기기·환경 ID와 계정·Emulator 데이터는 제외한다. Debug/Release의 표준 연결 설정은 유지한다.

DeepLink SDK 메모 주석은 동작 변경이 없는 별도 작업이므로 제외한다. Xcode Cloud 및 성능 감사 작업도 제외한다. 이번 승인은 GitHub push나 배포 승인이 아니다.

## Shared vs private QA settings

공용 계약은 local-qa.md를 따른다. Config/LocalQA-Info.plist는 ignored이며 현재 기기에서는 기존 비공개 메타데이터를 연결한다. 예제에는 실제 Simulator/환경 ID가 없다. 사용자 scheme, 테스트 인증정보, 서버 export/백업, 기록 원문, 로그, 빌드 산출물은 커밋하지 않는다.

개발 문서의 ${REPOSITORY}, ${FEATURE_WORKTREE}, ${PRIVATE_QA_ROOT}, ${PRIVATE_RECOVERY_ROOT}, ${PRIVATE_BUILD_ARTIFACTS}는 실제 개인 경로를 대체한 표기다. 이번 최종 tree에서 개인 경로를 제거한다. 이미 존재하는 d968f5d 문서 이력에 경로가 있었으므로 과거 커밋 자체까지 정리하려면 별도의 이력 재작성 판단이 필요하다. 이번 작업은 기존 이력을 재작성하지 않는다.

## Validation contract

최종 커밋의 별도 checkout에서 Debug/Release 빌드와 qa_configuration/account_stores/garden_share/qt_isolation 회귀 및 git diff --check를 수행한다. Release 산출물의 QA metadata, emulator switches, guard symbols와 private identifiers를 검사한다. 데이터 초기화/계정 재생성/Simulator UI 자동화는 하지 않는다. 빌드 결과와 최종 commit IDs는 작업 최종 보고에 기록한다.

물리 iPhone 및 운영 사용자 인증은 이번 최종 동결 작업의 추가 검증 범위가 아니다. 개발자의 수동 승인과 자동 빌드·회귀 결과를 구분한다.
