# Activity & Share V1.0 — Manual QA Revision 2

2026년 12월 13일. `codex/activity-share-v1`, HEAD `3356fd40881a4674872f2250af52b0f4be4450d7`의 기존 미커밋 변경을 유지한 상태에서 수정했다. 작업공간은 `${FEATURE_WORKTREE}`이다. 정식 main 작업공간 `${REPOSITORY}`의 기존 미커밋 변경은 그대로 보존했다. merge, commit, push, 운영 Firebase 변경 및 배포는 실행하지 않았다.

## 필사 판정 원인과 수정

공통 저장 계약과 Garden 집계는 이미 임의의 구절 및 모든 필사 sourceType을 인정하고 있었다. 모든 실제 필사 진입점은 `WriteView.persistCurrentRecord()`로 모이며 정확도 완료 판정 → 소유권 확인 → SwiftData 저장 성공 → 공통 완료 이벤트 순서를 따른다. 특정 추천 구절만 저장하거나 이벤트를 전달하는 분기는 없었다.

불일치는 화면의 완료 표시 조건에 있었다. 홈의 Garden 요약은 추천 말씀 전용 `isTodayVerseCompleted`를 사용했고, 오늘의 QT 화면은 진입점에서 넘긴 플랜 과제 완료 여부 또는 false를 사용했다. 따라서 일반 필사 기록이 저장되어 있어도 해당 화면이 미완료로 표시될 수 있었다.

홈의 일일 필사 표시는 공통 타임라인의 당일 필사 횟수를 사용하도록 변경했다. QT 화면도 현재 계정의 삭제되지 않은 실제 `WritingRecord`를 조회하여 당일 완료 여부를 계산한다. 홈의 추천 말씀 카드 자체의 접힘 상태와 플랜 과제 진행도는 기존 전용 기준을 유지한다. 정확도, 한글 입력 조건, 저장 함수, 플랜 진행도 및 기록 소유권 코드는 이번 수정에서 변경하지 않았다. 화면 열기·초안·취소·실패 경로에 새 완료 이벤트를 추가하지 않았다.

| 진입 경로 | 최종 저장 경로 / source |
| --- | --- |
| 홈 오늘의 말씀, 성경 탭 직접 선택, 검색·말씀 상세, 저장한 말씀 | WriteView / direct |
| 주제별 말씀 및 여러 구절 | WriteView / theme |
| 개인 말씀 모음 및 여러 구절 | WriteView / customList |
| 플랜 허브·플랜 상세·홈 플랜·QT의 플랜 연결 | WriteView / plan |

위 표는 코드 조사 결과다. 각 경로의 실제 입력·저장 조작을 모두 완료했다는 의미는 아니다.

## 축하 화면과 애니메이션

실제 축하를 fullScreenCover로 표시한다. 브랜드·달성 날짜, 벡터 꽃, 축하 문구, 필사·기도·QT의 독립 완료 배지, 큰 숫자의 두 연속 기록 카드, 전체 너비의 세로 공유/닫기 버튼 순서다. 공유 화면의 버튼 라벨 스타일을 공통 컴포넌트로 추출해 재사용했다. Safe Area 하단 버튼과 스크롤 본문을 분리했다. 기본 글자 크기에서는 두 통계 수치와 버튼이 함께 보인다. 큰 글자에서는 본문을 스크롤하며 버튼은 계속 접근할 수 있다.

벡터는 `GardenBloomIllustration`에 독립시켰다. Shape 기반 줄기·잎, 개별 꽃잎 Ellipse, 중심 꽃봉오리와 radial glow로 구성한다. 전체 아이콘 확대 대신 줄기 trim, 잎 펼침, 8개 꽃잎의 중심축 scale 및 순차 spring으로 개화를 표현한다. 추가 라이브러리·이미지 에셋은 없다.

| 경과 시간 | 단계 시작 |
| --- | --- |
| 0.00s | 크림색 화면 |
| 0.10s | 씨앗 |
| 0.25s | 줄기 성장 |
| 0.55s | 잎 |
| 0.80s | 봉오리 |
| 1.00s | 접힌 꽃잎 |
| 1.20s | 꽃잎 펼침 |
| 1.75s | 빛·축하 문구 |
| 1.95s | 완료 배지 |
| 2.20s | 두 통계·하단 버튼 |

이는 코드의 단계 시작 시간이며 기기에서 프레임 단위 실측한 시간이 아니다. 각 단계에 짧은 전환 애니메이션이 겹친다. Reduce Motion에서는 정적 완료 상태를 즉시 표시하고 꽃잎 spring도 생략한다. 실제 축하에는 상단 건너뛰기 및 닫기가 있고 완료 시 가벼운 햅틱을 요청한다. 햅틱의 실제 감각은 Simulator에서 검증하지 않았다.

PrayerCompletionView의 아멘 연출은 변경하지 않았다. 기존 아멘 완료 콜백 이후 이벤트, 계정·오늘 날짜 확인, 저장 화면 종료 대기, UID/날짜 ledger claim 정책을 유지했다. 자동 축하의 마지막 활동별 실제 전환은 이번 실행에서 재현하지 않았다.

## DEBUG 미리보기

경로: **프로필 → 맨 아래 ‘전체 달성 미리보기’ → 일수 선택 → ‘개화 애니메이션 재생’**. 축하 화면 상단 ‘다시 재생’으로 반복한다. 상단 X와 하단 닫기는 설정 화면으로 돌아간다.

미리보기는 실제 모델·Firebase·축하 ledger를 호출하지 않는다. 활동 일수와 전체 달성 일수만 값으로 전달한다. 미리보기의 공유 버튼은 실제 정원 공유 화면 이용 안내를 표시하여 가상 수치를 공유하지 않는다. 실제 자동 축하의 공유 버튼은 실제 GardenShareData로 기존 공유 화면에 연결된다.

프로필 진입점과 미리보기 구현을 `#if DEBUG`로 감쌌다. Release 빌드 성공 및 Release 실행 파일의 `GardenCelebrationPreview` 심볼 0개를 확인했다. Release 앱을 설치해 화면을 직접 확인하지는 않았다.

## 정원 및 말씀 상세 Sheet

정원 잔디 카드 상단의 소형 공유 링크만 제거했다. 제목과 월 이동 버튼은 같은 행에 정렬하고 잔디 아래 큰 CTA는 유지했다. 두 연속 통계는 기존처럼 큰 CTA 아래 ‘루틴 요약’에 있다. 첫 행 왼쪽 연속 활동, 오른쪽 총 기록, 다음 행 연속 전체 달성이다. 색상 강도·꽃 판정·날짜 선택 계산은 변경하지 않았다.

말씀 상세 Sheet의 기도/필사 버튼은 동일한 전체 너비·최소 높이 52pt·여백·코너·연한 초록 배경·테두리를 사용한다. 저장/공유는 같은 높이의 가로 2열, 각각의 독립 테두리를 사용한다. 기도 아이콘, 말씀·장절·저작권·상단 제목·닫기·기존 콜백은 유지했다.

## 변경 파일 — 이번 Revision 2

| 파일 | 내용 |
| --- | --- |
| VerseGarden/Views/HomeView.swift | 일일 필사 상태를 당일 실제 기록으로 계산 |
| VerseGarden/Views/TodayQuietTimeView.swift | 계정별 실제 필사 Query 및 일일 상태, 외부 완료 플래그 제거 |
| VerseGarden/Views/QTView.swift | QT 진입 인자 정리 |
| VerseGarden/Views/CommunityDetailView.swift | QT 진입 인자 정리 |
| VerseGarden/Views/GardenCelebrationView.swift | 전체 화면 축하·단계 연출·반응형 본문과 고정 액션 |
| VerseGarden/Views/Components/GardenBloomIllustration.swift | 독립 벡터 꽃 컴포넌트 신규 |
| VerseGarden/Views/Components/GardenActionButtonLabel.swift | 기존 공유 버튼 스타일을 공통 라벨로 추출 |
| VerseGarden/Views/GardenShareView.swift | 위 공통 라벨 사용; 카드/비율/테마/내보내기 동작 유지 |
| VerseGarden/Views/GardenCelebrationPreviewView.swift | DEBUG 전용 일수 설정·반복 재생 신규 |
| VerseGarden/Views/ProfileView.swift | DEBUG 전용 미리보기 링크 |
| VerseGarden/Views/GrassView.swift | 중복 소형 공유 링크 제거 |
| VerseGarden/Views/BibleReaderView.swift | 말씀 상세 Sheet 버튼 라벨 스타일 통일 |
| scripts/tests/GardenTimelineRegression.swift | 임의 구절·4개 source·저장/삭제 집계 회귀 추가 |
| docs/activity-share-v1-revision2.md 및 증거 폴더 | 결과 및 검증 근거 |

그 밖의 git status 변경 파일은 이전 작업부터 있던 변경이며 이번 수정과 함께 보존했다.

## 실행 환경과 데이터 보존

`iPhone 18 Pro — VerseGarden QA` / iOS 27.2 / `4DB66851-E6C7-4E42-B8FE-D5CDE00619EF`에 최종 Debug 앱을 덮어 설치하고 실행했다. QA 빌드 사본의 Swift 파일 전체를 작업공간과 바이트 비교해 불일치 0개를 확인했다. 설치된 실행 파일 및 Debug dylib도 빌드 산출물과 비교했다. Firebase 설정은 실행용 사본에서만 demo 프로젝트와 localhost Emulator를 사용한다.

QA 프로젝트는 `demo-versegarden-deletion-phase1`, Auth 39099 / Firestore 38080 / Functions 35001이다. 운영 프로젝트에 접속하여 수정하지 않았다. 기존 로컬 Firestore 상태를 export·백업한 후 동일 데이터를 사용해 로컬 서버를 복구했고, 현재 로컬 LaunchAgent로 실행 중이다. 관리 화면은 http://127.0.0.1:34000 이다.

현재 QA B 로그인 상태다. App Group DB에서 B 필사 6·기도 1, A 필사 2·기도 1을 확인했다. 두 계정 QT는 각각 1개이며 업데이트 전후 디코딩된 QT 데이터가 일치했다. 두 계정의 축하 ledger도 일치했다. 이번 UI 검증은 필사·기도·QT 완료 기록을 추가하지 않았다. 말씀 저장/해제를 왕복 확인해 저장 말씀 수는 다시 0개다. 말씀 상세를 새로 열면서 기존 레거시 열람 로그는 4→5로 증가했다. 임의 삭제·마이그레이션·축하 이력 리셋은 하지 않았다.

앱 재실행은 `${PRIVATE_QA_ROOT}/다시실행.command`를 사용한다. 로컬 서버 실행기·백업·환경 안내는 `${PRIVATE_QA_ROOT}`에 있다.

## 자동 검증

- 최종 Debug Simulator 빌드 성공.
- 최종 Release Simulator 빌드 성공. DEBUG 미리보기 심볼 제외 확인.
- Garden timeline 회귀 성공: 임의 구절·direct/theme/customList/plan, 삭제 제외, 시간대/날짜 경계, 읽기 제외와 과거 로그 보존, 6개 완료 순서, 반복 저장, ledger 재오픈 및 UID 분리, 두 연속 기록 계산.
- Account stores 회귀 성공: 프로필·공동체/QT 콘텐츠, 필사 소유권·UUID 충돌·재오픈, 플랜 콜백, 기도 기록·초안.
- QT isolation 회귀의 exercise 및 reopen 성공.
- Plan ownership 회귀 성공.
- git diff --check 성공.

자동 테스트는 독립된 임시 데이터/저장 키를 사용한다. 실제 QA 계정 활동을 주입하는 테스트 앱으로 실행하지 않았다.

## 실제 Simulator 조작으로 확인

| 항목 | 확인한 범위 |
| --- | --- |
| 홈 일일 상태 | 기존 B 필사 기록으로 말씀·기도·QT 모두 완료 표시, 활동 8회 |
| 정원 | 소형 공유 제거, 12월→11월→12월 이동, 13일 8회·전체 달성 표시 |
| 큰 공유 CTA | 실제 공유 화면 열림, 하루의 기록·카드 1/6·정사각형 최초 선택 |
| 이미지 저장 | 두 비율 각각 저장 성공 안내; Photos DB 최신 파일 1080×1080, 1080×1920 |
| 공유하기 | 실제 iOS 공유 시트 표시 및 닫기; 외부 전송은 하지 않음 |
| 개화 미리보기 | 줄기 초기 상태와 꽃이 핀 완료 상태, 반복 재생으로 초기화 확인 |
| 일수 변경 | 7/3 → 8/4로 변경 후 해당 수치 렌더링 |
| 닫기 | 상단 X 및 하단 닫기 후 미리보기 설정 화면 복귀 |
| 미리보기 공유 | QA 안내 표시; 실제 데이터/ledger 변경 없음 |
| Reduce Motion | 메뉴에서 켠 후 재생 시 즉시 정적 완료; 검증 후 원래 설정 복원 |
| 큰 글자 | 글자 크기 4단계 증가 후 문구·배지 렌더링, 통계 스크롤 접근·하단 버튼 유지; 원래 크기로 복원 |
| 말씀 상세 | 시편 23:4에서 확장 Sheet의 4개 버튼과 테두리 확인 |
| 말씀 저장/해제 | 하트 상태 전환 및 원상 복귀 확인 |
| 말씀→기도 | 시편 23:4 본문/장절이 기도 편집 화면으로 전달됨 |
| 말씀→필사 | 시편 23:4 본문/장절이 필사 화면으로 전달됨; 미입력 완료 버튼 비활성 |

## 개발자 추가 확인 항목 — PASS 아님

- 각 필사 경로에서 한국어 조합·띄어쓰기·정확도 조건을 충족해 실제 저장하고 홈/QT/정원 상태가 함께 바뀌는지. 자동 테스트는 저장 모델·집계 기준을 검증했고, 이번 UI 자동화에서는 필사 완료 저장까지 수행하지 못했다.
- 필사/기도/QT 각각이 마지막 활동일 때 실제 자동 축하, 아멘 전체 연출 이후 연결, 건너뛰기, 실제 축하 공유 CTA. A/B의 오늘 ledger를 리셋하지 않아 재현하지 않았다.
- 실제 계정 전환·재로그인·앱 재실행·과거 동기화 조합의 자동 축하 중복 방지 전체 흐름. 계산과 ledger의 자동 회귀만 완료했다.
- 공유 카드 스와이프·다른 카드에서 테마/비율 변경 후 위치 유지. CUA 드래그로 페이지 변화가 확인되지 않아 완료로 처리하지 않았다.
- 말씀 상세의 시스템 공유 시트, 긴 장절의 다양한 화면 크기와 접근성 최대 글자 크기. 시편 23:4의 기본 크기 확장 Sheet와 두 연결·저장/해제까지만 조작했다.
- 작은 iPhone, 접근성 최대 글자 크기, 실제 iPhone 햅틱·외부 앱 공유.
- 꽃잎 펼침의 속도·브랜드 표현과 최종 디자인 승인. 약 2.2초 연출은 구현/렌더링을 확인했으며 최종 UX 승인은 개발자가 진행한다.

## 증거

- [Debug 빌드](activity-share-v1-revision2-evidence/build.log)
- [Release 빌드](activity-share-v1-revision2-evidence/release-build.log)
- [Garden 회귀](activity-share-v1-revision2-evidence/regression.log)
- [계정 회귀](activity-share-v1-revision2-evidence/account_stores-regression.log)
- [QT 회귀](activity-share-v1-revision2-evidence/qt_isolation-regression.log)
- [플랜 회귀](activity-share-v1-revision2-evidence/plan_ownership-regression.log)
- [데이터 확인](activity-share-v1-revision2-evidence/preservation.log)
- [최종 축하 미리보기](activity-share-v1-revision2-evidence/celebration-preview.png)
