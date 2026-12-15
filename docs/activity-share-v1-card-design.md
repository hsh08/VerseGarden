# Activity & Share V1.0 — Share Card Design Finalization

2026년 12월 13일. 기능 worktree `${FEATURE_WORKTREE}`, 브랜치 `codex/activity-share-v1`, HEAD `3356fd40881a4674872f2250af52b0f4be4450d7`에서 수정했다. 커밋·stage·stash·merge·push·운영/TestFlight 배포를 실행하지 않았다.

## 보존 상태

카드 디자인 직전 기능 소스/테스트 23개와 tracked diff, SHA-256 manifest를 `${PRIVATE_RECOVERY_ROOT}/revision3-before-card-design-20261213`에 보존했다. 복구용 파일 스냅샷이며 Git commit은 아니다. Firebase 설정, 인증정보, QA 데이터, 이미지와 빌드 산출물은 포함하지 않았다.

Revision 3의 `BibleReaderVerseSheet.swift`와 호출부, 삭제/재달성 회귀 검사 모두 실제 기능 worktree에 있었다. 시작 시 QA 실행 사본과 Swift 소스의 불일치는 0개였다. [Revision 3 보존 기록](activity-share-v1-revision3.md)에 당시 빌드·실제 QA 범위와 미검증 항목을 별도로 정리했다. 승인된 축하 화면·꽃 애니메이션·말씀 Sheet는 이번에 변경하지 않았다. 축하와 정원의 공유 진입부에는 소유자 정보 전달만 추가했다.

## 카드 디자인

색상은 기존 AppColors의 scripturePaper, gardenDeep, gardenSecondary 및 기존 잔디 단계 색을 우선했다. 새 캐릭터/이미지 에셋, 외부 이미지 생성, 서버 API/컬렉션/Functions를 추가하지 않았다.

| 카드 | 디자인과 데이터 |
| --- | --- |
| Daily Achievement | 큰 N/3, 필사·기도·QT 각각의 실제 완료/대기 표시, 기준 날짜. 정사각형은 세 아이콘 가로 배치, 스토리는 개별 상태 행으로 구성. 미완료일에는 전체 달성 문구 없음 |
| Activity Streak | 큰 중앙 숫자와 짧은 연속 활동 설명. 보조 통계를 줄이고 숫자·단위·설명을 구분. 스토리 숫자와 여백을 별도로 조정 |
| Bloom | 기존 개화 일러스트의 고정 완료 단계를 재사용. 꽃 중심 구성, 완료 문구와 세 활동을 표시. 딥그린에서도 꽃이 보이도록 크림색 원형 면 적용. 실제 전체 달성일만 제공하며 렌더러도 미완료 Bloom 요청을 거절 |
| Daily Statistics | 실제 필사·기도·QT 횟수와 두 연속 기록. 정사각형은 3열 수치 카드, 스토리는 큰 숫자의 세 행과 두 연속 기록을 배치 |
| Weekly Garden | 월~일 실제 기록, 날짜 범위와 진행/지난/예정 상태, 활동일·전체 달성일. 정사각형은 7일 셀, 스토리는 7개 날짜 행. 미래 날짜는 예정·빈 활동으로 구분 |
| Monthly Garden | 기준 연월·월요일 기준 달력·기존 잔디 색과 전체 달성 꽃. 스토리는 큰 그리드와 두 날짜 수, 정사각형은 간결한 요약. 6줄 달력도 수용 |

GardenAchievement와 GardenActivityTimelineBuilder의 집계·전체 달성·날짜 계산, GrassCell의 기존 색 함수를 재사용한다. 공유 시점의 집계 결과를 한 번 계산한 불변 스냅샷으로 사용한다. 미래 활동은 집계에 넣지 않고, 연말을 넘는 주간 범위에는 양쪽 연도를 표시한다.

출력은 기존 360×360 / 360×640pt의 3배 렌더링으로 1080×1080 / 1080×1920이다. 스토리는 상단 234px, 하단 246px에 콘텐츠를 두지 않는 여백을 사용한다. 카드 전용 View만 렌더링하므로 앱 내비게이션·페이지 표시·선택 컨트롤은 이미지에 포함되지 않는다.

## 공개 닉네임과 보호

기존 users 프로필의 공개 `nickname`을 재사용한다. 고유 아이디 등록 시스템이나 새 필드를 추가하지 않았다. 닉네임은 앱의 공개 이름이며 별도 SNS 계정 소유권/고유성 검증을 의미하지 않는다.

모든 카드 하단은 좌측 VerseGarden, 우측 @공개닉네임 구조다. 선행 @를 정리하고 한글·영문을 지원한다. 긴 닉네임은 한 줄 안에서 축소/말줄임 처리한다. 공개 닉네임이 없거나 이메일/현재 UID를 포함하는 값이면 브랜드만 표시한다. 이메일·UID를 이름의 대체값으로 사용하지 않는다.

기존 공유 화면의 카드·페이지·비율·배경·하단 액션 구조를 유지하고, 배경 아래에 공개 아이디 표시 토글과 공식 SNS 태그 안내만 추가했다. 토글 상태와 공개 이름을 미리보기와 실제 렌더러가 함께 사용한다. 공식 계정 태그는 안내 문구에만 고정 표기하며 카드의 개인 아이디 대체값으로 쓰지 않는다.

- 스냅샷 소유자와 현재 AccountSession이 일치해야 화면/내보내기가 유효하다.
- 프로필의 소유자와 loadedUserID도 일치해야 공개 이름을 사용한다.
- 계정 전환 시 이미지와 안내를 비우고 공유 화면을 닫는다. 유효하지 않은 화면은 터치와 접근성에서도 숨긴다.
- 공개 표시명/숨김 상태가 바뀌면 공유 이미지 캐시를 비운다.
- 저장 중 옵션을 잠그고 사진 권한 대기 후 소유권과 요청한 렌더 옵션을 재확인한다.
- 렌더러에는 날짜·횟수·연속 기록·공개 표시명만 전달한다. UID·이메일·기도 제목/원문·QT 원문·기록 ID를 전달하지 않는다.
- 새 영속 설정 키나 데이터 모델이 없어 계정 삭제 정리 계약을 확장할 필요가 없다. 기존 AccountSession 세대/삭제 fence와 bloom ledger 정리를 유지한다.

## 이번 변경 파일

| 파일 | 변경 |
| --- | --- |
| VerseGarden/Services/GardenShareContent.swift | 카드 집계 스냅샷, 기간/미래 날짜 상태, 공개 이름 정규화와 소유권 검사 신규 |
| VerseGarden/Views/Components/GardenExportCard.swift | 카드 6종·비율별 콘텐츠 및 공통 브랜딩·ImageRenderer 신규 분리 |
| VerseGarden/Views/GardenShareView.swift | 공개 이름/숨김 설정 전달, 간결한 공식 태그 안내, 이미지·계정 보호 |
| VerseGarden/Views/GrassView.swift | 실제 공유 스냅샷 소유자 전달 |
| VerseGarden/Views/GardenCelebrationView.swift | 실제 축하의 공유 스냅샷 소유자 전달 |
| scripts/tests/GardenShareRegression.swift, run_garden_share.sh | 집계/기간/프로필/개인정보 headless 자동 검사 |
| scripts/tests/share-cards/ | 별도 번들·App Group에서 렌더러만 검사하는 재현 가능한 테스트 코드·사용법 |
| docs/activity-share-v1-revision3.md, activity-share-v1-card-design.md, activity-share-v1-commit-scope.txt | 보존·검증·통합 범위 기록 |

이전 Activity/Revision 1~3 변경도 그대로 남아 있다. Git 후보 전체는 [범위 목록](activity-share-v1-commit-scope.txt)을 기준으로 검토한다. 테스트 인증정보, Firebase plist, QA 임시 프로젝트/데이터, 이미지, 빌드 로그 및 기존 `*-evidence/`는 후보에서 제외한다. 실제 stage/commit은 하지 않았다.

## 검증 결과

- 최종 Debug/Release Simulator 빌드 성공.
- 공유 전용 자동 회귀 성공: 실제 횟수·N/3·Bloom 제공 조건, 월요일 주간, 진행/지난/예정 기간, 미래 날짜 제외, 연말 주간 범위, Garden과 동일한 셀 집계, 6줄 달력, 연속 1/7/30/100/1000일.
- 공개 이름 자동 검사 성공: A/B 소유자·프로필 불일치 거절, 비어 있는 값, @ 중복, 한글·영문·긴 닉네임, 이메일/UID/제어문자 제외, 숨김 상태.
- 집계 payload의 JSON에 UID·이메일·기도 제목/원문·QT 원문·기록 ID가 없음을 확인.
- 별도 테스트 앱에서 이미지 27건을 메모리로 렌더링해 성공. 6종×두 비율(테마 순환), 해상도, 빈 이미지 아님, 실제 SwiftUI 콘텐츠 높이, 표시/숨김/이름 없음의 픽셀 비교, 긴 한글 이름, 연속 1/7/30/100/10000일, 6줄 월간, 미완료 Bloom 거절, PNG 메타데이터를 검사했다. 숨김 이미지와 이름 없는 이미지는 동일하고 표시 이미지와는 달랐다.
- 자연 높이 검사에서 발견한 꽃/월간 카드의 초과를 보정했다. 반복 UI 조작·브라우저 자동화·화면 녹화·대량 스크린샷을 수행하지 않았다. 렌더 테스트는 화면 캡처가 아니며 이미지 파일도 저장하지 않았다.
- Release 실행 파일의 GardenCelebrationPreview 및 GardenShareRenderQA 심볼은 각각 0개다. 테스트 앱 코드는 scripts 아래에만 있고 제품 타깃에 포함되지 않는다.
- main의 두 미커밋 Swift 파일 내용 해시와 상태가 작업 전후 동일함을 재확인했다.
- git diff --check 성공. 생성 프로젝트, 빌드 로그와 결과는 Git 밖 `${PRIVATE_BUILD_ARTIFACTS}/card-design`, `${PRIVATE_BUILD_ARTIFACTS}/card-render-*`에 있다.

## 개발자 직접 QA

기존 iPhone 18 Pro QA Simulator에 최종 Debug 앱을 보존 설치하고 실행했다. 기능 worktree와 QA 사본의 Swift 146개가 모두 일치하며 설치된 실행 파일/Debug dylib도 최종 빌드와 일치한다. 설치 전후 기존 필사 6건·기도 1건 및 계정별 QT/축하 이력 4개 저장 항목의 내용 해시가 모두 일치했다. A/B를 로그아웃하거나 초기화하지 않았다. 브랜드 디자인 전용 계정은 로컬 demo Emulator에만 생성했고 실제 활동 기록은 넣지 않았다. 로그인 정보는 Git 외부 `${PRIVATE_QA_ROOT}/브랜드QA로그인.txt`에 있다. 기존 로그인 상태에서 프로필 → 계정 설정 → 로그아웃 후 이메일 로그인으로 사용할 수 있다.

다음은 이번에 실제 사용자 조작 PASS로 보고하지 않는다.

- 6종·세 배경·두 비율의 최종 시각적 승인, 한글 줄바꿈과 긴 닉네임의 가독성.
- 공개 아이디 토글의 실제 터치, 미리보기/사진 저장 결과 일치, 실제 A/B 전환 후 캐시 노출 여부.
- 새 카드로 이미지 저장·iOS 공유 시트, 실기기 Instagram/Threads 표시 및 인터페이스 안전 여백.
- 작은 기기와 큰 Dynamic Type에서 추가 설정 접근성. 카드 이미지 글자 크기는 고정 기준이며 조작 화면은 기존 대응을 유지한다.
- 브랜드 계정 로그인 UI와 실제 활동 저장. Bloom은 직접 필사·기도·QT를 완료한 날짜에 표시된다.
- Release 앱 설치/실기기 검증과 main 조합 소스의 빌드.

## main 통합 준비

정식 경로 `${REPOSITORY}`은 main이며 현재 HEAD는 기능 브랜치와 같다. 조사 당시 main의 미커밋 Swift 파일은 VerseGardenApp.swift와 VerseGardenDeepLink.swift였다. xcodecloud 및 성능 감사 문서/증거도 별도 untracked 상태였다. 이 파일들을 변경하거나 stash/reset/checkout하지 않았다.

공통 수정 파일은 VerseGardenApp.swift 한 개다. main은 인증 상태 구독을 onReceive에서 onChange로 바꾸는 수정, 기능 쪽은 GardenCelebrationHost 연결을 다른 위치에 추가했다. 임시 파일에서 git merge-file -p로 검사한 텍스트 조합은 충돌 없이 끝났다. 실제 merge/통합 파일 쓰기는 하지 않았고 조합 소스의 빌드는 아직 수행하지 않았다.

HomeView, QTView, TodayQuietTimeView, CommunityDetailView는 일일 필사 판정과 QT initializer 인자가 함께 바뀌므로 한 묶음으로 통합해야 한다. 기존 개인 맞춤 QT 콘텐츠/저장·플랜/계정 모델은 이 디자인 수정에서 변경하지 않았다. 현재 관찰된 main 미커밋 목록에는 QT 파일이 없었으며 이후 별도 QT 변경이 추가되면 다시 비교해야 한다. Garden/Bible 변경과 새 Sheet 파일도 함께 가져와야 한다.

통합 순서:

1. 개발자가 카드 디자인과 수동 QA를 승인한다.
2. 범위 목록에서 기능 소스·테스트·문서만 확인하고 커밋 범위를 별도로 승인한다. 이미지/로그/인증정보/QA 설정은 제외한다.
3. main의 진행 중 작업을 그대로 둔 채 별도 통합 worktree에서 feature 변경과 main 작업을 조합한다. main 인증 구독 수정과 개인 맞춤 QT 동작을 보존한다.
4. 조합 소스에서 빌드·공유/계정 회귀를 실행하고 결과를 리뷰한 뒤 main merge 여부를 별도로 결정한다.

디자인 동결, main merge, GitHub push 및 배포는 이번 작업에서 진행하지 않았다.
