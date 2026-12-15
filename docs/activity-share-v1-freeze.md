# Activity & Share V1.0 — Freeze

2026-12-14 개발자가 iPhone 18 Pro QA Simulator에서 실제 필사·기도·QT와 공유 카드 6종을 확인한 뒤 현재 기능 및 기본 UI/UX를 승인했다. 이 승인을 기준으로 Activity & Share V1.0을 동결한다. 이번 통합에서는 기능/디자인을 추가하거나 변경하지 않는다.

## 동결 범위

- 일반 연속 활동 / 연속 전체 달성, 잔디와 꽃, UID·현지 날짜별 하루 한 번 축하
- 기존 기도 아멘 이후 축하 연결, 모든 정상 필사 기록의 일일 인정, 말씀 상세 Sheet
- 실제 집계 기반 공유 카드 6종, 1080×1080 / 1080×1920, 크림·딥그린·화이트
- 기존 공개 닉네임 / 숨김 설정, 사진 저장과 시스템 공유 시트

필사 플랜 공유 카드, 캐릭터, 리포트 및 Recap은 포함하지 않는다. 기존 필사 플랜/QT/기도 기능과 데이터 모델은 유지한다.

## 보존 및 커밋 범위

[선별 파일 목록](activity-share-v1-commit-scope.txt)의 기능 소스, 재사용 가능한 테스트, 개발 문서를 대상으로 한다. 생성 이미지/영상/로그/빌드, 테스트 인증정보, Emulator 설정/데이터 및 기존 main의 관련 없는 작업은 제외한다. 이전 보고의 evidence 링크는 로컬 조사 기록이며 생성 증거 파일은 Git에 포함하지 않는다.

Revision 3 복구 스냅샷의 23개 파일 해시를 재확인했다. 직전 디자인 완료 시 실제 기능 소스와 QA 사본 Swift 146개가 일치했다. 이번 작업 시작 시 이전 `${PRIVATE_QA_ROOT}`와 `${PRIVATE_BUILD_ARTIFACTS}/card-design`은 없어 현재 시점의 QA 사본 대조는 재실행할 수 없었다. QA Simulator를 실행/재설치/초기화하지 않고 기존 데이터를 보호한다.

## 로컬 main 통합 원칙

정식 경로는 `${REPOSITORY}`이다. Desktop의 별도 저장소는 통합 대상이 아니다. main의 기존 미커밋 App 인증 관찰 수정과 DeepLink 수정, untracked Xcode Cloud/성능 감사 작업을 별도로 보존한다. 해당 작업을 커밋하거나 stash/reset/강제 checkout하지 않는다.

별도 통합 worktree에서 기능 커밋과 main 미커밋 패치를 조합하여 Debug/Release 빌드, 관련 headless 회귀와 diff 검사를 수행한 뒤에만 로컬 main에 반영한다. 공통 App 파일에는 기능의 축하 연결과 기존 main의 인증 관찰 수정이 모두 남아야 한다. 통합 실행 결과와 commit/HEAD는 작업 최종 보고에서 확인한다.

GitHub push, Xcode Cloud 원격 트리거, Firebase 운영 변경, TestFlight/App Store 배포는 승인 범위가 아니다.

## 개발자 실행

Xcode에서 정식 경로의 `VerseGarden.xcodeproj`를 열고 VerseGarden scheme, Debug, iPhone 18 Pro QA Simulator를 선택한다. 로컬 QA에는 Edit Scheme → Run → Arguments → Environment Variables의 `VG_ACCOUNT_DELETION_EMULATOR=1`과 기존 localhost Auth 39099 / Firestore 38080 / Functions 35001 서버가 필요하다. 이 분기는 DEBUG 전용이며 Release에서는 사용되지 않는다.

이전 임시 서버 실행기/계정 안내 파일이 현재 없으므로 Emulator가 준비됐는지 확인한 후 Run한다. 기존 QA 기기 데이터와 인증을 초기화하거나, 테스트 도중 해당 환경 변수를 해제한 상태로 운영에 연결하지 않는다. 서버 복구/QA 재구성은 이번 Git 통합에서 수행하지 않는다.

실기기 SNS, 사진 권한별 저장, 실제 계정 전환과 통합 앱의 UI 조작은 별도 수동 확인 범위다. 개발자의 이번 Simulator 승인과 자동 테스트 결과를 구분한다.
