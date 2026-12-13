# VerseGarden Activity & Share V1.0 구현 보고

2026년 12월 12일 기준으로 구현과 검증 상태를 기록했다. 정식 저장소 `${REPOSITORY}`의 HEAD `3356fd4`에서 `codex/activity-share-v1` 브랜치를 생성했다. 작업공간은 `${FEATURE_WORKTREE}`이다. 정식 저장소의 기존 미커밋 App 및 DeepLink 변경은 해당 저장소에 보존되어 있어 추후 통합 시 함께 검토해야 한다.

## 구현과 파일 구성

| 파일 | 구현 내용 |
| --- | --- |
| Services/GardenAchievement.swift | 기존 병합 타임라인 기반 일일 목표·실제 횟수·두 연속 기록·월요일 주간 계산, 로컬 저장 이벤트, UID별 축하 표시 이력 |
| Services/GardenActivityTimelineBuilder.swift | 기존 연속 활동 호출자에도 말씀 읽기 인정, 미래 이벤트 제외 |
| Views/GrassView.swift | 기존 잔디 위 꽃, 두 연속 기록, 범례, 큰 공유 CTA와 기존 공유 버튼 연결, 자정·시간대 변경 재계산 |
| Views/GardenCelebrationView.swift | 원본 저장 기록 스냅샷, 완료 전환 확인, 모달 종료 대기, 하루 한 번 표시, Reduce Motion 적용 꽃 애니메이션 |
| Views/GardenShareView.swift | 공유 데이터, 여섯 카드, 세 배경, 페이지 선택, 두 비율, 독립 이미지 렌더러, Photos 저장·기본 공유·요약 복사 |
| Models/GardenActivity.swift 및 Services/GardenActivityStore.swift | 명시적 읽기 완료 판정과 방문 로그·완료 로그 중복 구분 |
| Views/VerseDetailView.swift 및 Views/BibleReaderView.swift | 자동 방문 기록을 명시적 읽기 완료 버튼으로 연결, 완료 상태 표시 |
| Views/WriteView.swift | 정상 저장 전후 전체 달성 상태 연결 |
| Views/Prayer/PrayerComposerView.swift | 저장 상태 포착 후 기존 아멘 애니메이션 완료 콜백에서 이벤트 전달 |
| Views/TodayQuietTimeView.swift | QT 정상 저장 전후 전체 달성 상태 연결 |
| VerseGardenApp.swift | 기존 RootTabView에 축하 호스트 연결 |
| Services/AccountDeletionCoordinator.swift | UID별 축하 표시 이력 삭제 대상 추가 |
| scripts/tests/GardenTimelineRegression.swift | 계산·활동 순서·저장 이력·경계 회귀 테스트 추가 |
| scripts/tests/run_garden_timeline.sh | 새 계산 파일을 기존 테스트 실행에 포함 |

## 계산 기준과 기존 코드 조사 결과

- 필사는 SwiftData의 소유권 검증된 WritingRecord, 기도는 PrayerWritingRecord를 사용한다. 삭제 대기 기록은 기존 `records(for:)` 필터를 따른다.
- QT는 UID별 QTStore의 completedAt이 존재하는 기록을 사용한다. QT 내부 prayerText는 PrayerWritingRecord를 생성하지 않아 독립 기도 횟수에 포함되지 않는다.
- 말씀 저장은 LikedVerseStore, 읽기는 GardenActivityStore를 기존 GardenActivityTimelineBuilder에서 병합한다. sourceId가 있는 미러 로그는 원본에 집계를 맡긴다. 과거 sourceId 없는 로그의 폴백 정책도 기존 구현을 따른다.
- 기존 읽기 로그는 상세 화면 onAppear에서 생성되어 방문을 의미했다. 두 말씀 상세 화면의 툴바에 명시적 읽기 완료 버튼과 완료 상태를 연결했다. `confirmed-read:` sourceId가 있는 읽기를 유효하게 인정한다. 과거 자동 방문 로그는 조회용으로 보관하고 새 연속 활동에서는 제외한다.
- 일반 연속 활동은 다섯 활동 중 하나 이상을 인정한다. 전체 달성은 필사·독립 기도·QT 각각 1개 이상이 필요하다. 횟수는 원본 기록별로 합산한다.
- 오늘 조건이 미충족이면 어제에서 연속 기록을 계산한다. 하루 이상 비어 있으면 끊는다. 미래 시각의 이벤트는 새 통계·공유에서 제외한다.
- 날짜는 기존 Garden과 같은 completedAt 기준이며 현재 기기 Calendar의 현지 날짜로 묶는다. 원본 날짜 필드를 불변 현지 날짜로 마이그레이션하지 않았다. 시간대가 바뀌면 같은 시각이 다른 현지 날짜에 속할 수 있다. 정원은 자정·시간대 변경 알림에서 다시 계산한다.
- 기존 잔디 색상은 읽기를 제외한 성장 활동 수를 사용한다. 꽃은 이 색상 위에 추가된다. 기존 월 이동, 선택 경계선과 활동량 점, 날짜별 상세 화면 진입 코드를 유지한다.

## 축하와 계정 격리

로컬 저장 직전 전체 달성 여부를 포착하고 성공 후 이벤트를 전달한다. QT 동기화·앱 시작 시 자동 이벤트를 생성하지 않는다. 기도는 기존 아멘 완료 화면의 종료 콜백에서 전달한다. 호스트는 저장 화면의 종료 시간을 기다리고 다른 모달과 비활성 상태가 끝난 다음 원본 기록을 다시 확인한다.

UID별 `versegarden_bloom_shown_<uid>`에 날짜 목록을 저장해 같은 날 삭제 후 재작성·재실행 시 재표시를 방지한다. 로그아웃 때는 재로그인 중복 방지를 위해 이력을 보관하며 계정 삭제 시 해당 UID의 키를 정리한다. 계정 세션이 바뀌면 대기 축하와 표시 중인 티켓을 비운다.

공유 화면은 AccountSession 세대와 Firebase 현재 사용자·삭제 차단 상태를 확인한다. 세션 변경 시 미리보기 표시를 숨기고 공유 이미지와 화면을 정리한다. 이미지 렌더링은 MainActor에서 동기로 수행하며 사진 권한 요청 후 세션을 다시 검사한다. Photos 저장 성공은 실제 저장 completion 이후에 표시한다.

## 카드와 내보내기

Daily Achievement는 세 목표 상태, Activity Streak는 두 연속 기록, Bloom은 전체 달성 꽃, Daily Statistics는 세 실제 완료 횟수, Weekly Garden은 월요일~일요일, Monthly Garden은 기존 성장 색상의 월간 기록을 보여준다. Bloom은 전체 달성 날짜에만 선택 가능하다. 일간·주간·월간 기준 날짜와 진행 중 기간을 표시한다.

크림·딥그린·화이트 배경을 제공한다. 공유 전용 SwiftUI 뷰를 360×360 또는 360×640 포인트로 만들고 ImageRenderer scale 3으로 내보낸다. Stories는 위아래 270픽셀의 여백을 둔다. 카드에는 브랜드와 @verse5arden, 활동 종류·수치·기간만 전달한다.

현재 앱에 Meta App ID와 Instagram 조회 스킴 설정이 없어 이미지 저장·기본 공유 시트 흐름을 제공한다. 직접 Stories 공유는 등록된 Facebook App ID와 URL 스킴·pasteboard 설정이 필요하다. 공식 문서를 확인했다. [Meta Sharing to Stories](https://developers.facebook.com/documentation/instagram-platform/sharing-to-stories)

Threads는 기본 공유 시트 대상 앱에서 게시를 마무리하는 흐름이다. SNS 게시 완료를 앱에서 표시하지 않는다. 실제 iPhone의 SNS 앱 연동은 아래 실기기 항목에 남아 있다.

## 단계별 검증

| 단계 | 결과와 증거 |
| --- | --- |
| Phase 1 조사 | 위 원본·미러·계정·완료 UX·날짜 기준 확인 |
| Phase 2 계산 | 기존 타임라인과 확장 회귀 테스트 통과. regression.log 참고 |
| Phase 3 정원 | 앱 빌드 통과. 합성 기록 화면 시각 검수 |
| Phase 4 축하 | 표시 이력·전환 계산 테스트 통과. 합성 축하 화면 확인. 실제 저장 화면에서의 전체 통합 검증은 보류 |
| Phase 5 카드 | 합성 데이터로 공유 화면 표시와 여섯 레이아웃 렌더링 확인 |
| Phase 6 내보내기 | 6 템플릿 × 3 테마 × 2 크기의 36개 PNG 생성 및 CGImage 픽셀 크기 assertion 통과 |
| Phase 7 회귀 | 앱 전체 Debug Simulator 빌드, Garden·계정 저장소·QT·말씀 저장 격리 테스트 통과. UI 전 범위 및 SNS 실기기 검증은 보류 |

## 필수 QA 항목별 상태

| QA 항목 | 결과 |
| --- | --- |
| 유효 활동 하나로 연속 활동 인정 | 계산 테스트 통과, 명시적 읽기 포함·방문 제외 |
| 필사·기도·QT 전체 달성 | 계산 테스트 통과 |
| 모든 활동 순서의 축하 | 6개 순서의 상태 전환 계산 통과. 실제 저장 UX 6개 순서 통합은 미검증 |
| 반복 완료 목표 중복 방지와 횟수 | 계산 테스트 통과 |
| 과거 기록 소급 | 원본·과거 로그 병합 회귀 통과 |
| 삭제 후 통계·꽃 갱신 | 원본 삭제·계산 회귀 통과. 실제 삭제 버튼부터 UI까지 통합은 미검증 |
| 오늘 미완료·어제까지 유지 | 계산 테스트 통과 |
| 자정·월·연도·서머타임 | Seoul/Los Angeles/UTC 계산 테스트 통과 |
| 오프라인·동기화 중복 방지 | 미러 중복 제거·QT 로컬 저장 회귀 통과. 네트워크 단절 통합 시나리오 미검증 |
| 계정 A/B 통계·공유·축하 격리 | 기존 저장소·세션 회귀와 축하 이력 테스트 통과. 공유 중 실제 로그인 전환 UI 미검증 |
| 재실행 중복 축하 방지 | UserDefaults 재오픈 테스트 통과. 앱 강제종료 포함 통합 미검증 |
| 기존 아멘 애니메이션 | 기존 구현을 유지하고 종료 콜백 연결. 정상 기도 완료부터 전체 화면 전환까지 통합 미검증 |
| Garden 색상·월 이동 | 기존 색상 함수 재사용, 화면 확인. 월 이동 터치 회귀 미검증 |
| 날짜별 상세 조회 | 기존 NavigationLink 유지. 실제 상세 화면 진입 UI 미검증 |
| 카드 선택·테마 전환 | 선택 상태와 분기 빌드, 각 조합 렌더 통과. 실제 스와이프·선택 제스처 미검증 |
| 한글 잘림·UI 포함 | 대표 카드 시각 검수. Bloom 정사각형 제목 잘림 수정. 내보내기는 카드 전용 뷰 사용 |
| 두 이미지 크기 | 36개 PNG 모두 1080×1080 / 1080×1920 assertion 통과 |
| 이미지 생성 중 계정 전환 | 동기 렌더 및 비동기 권한 후 세션 검사 구현. 실제 전환 통합 미검증 |
| 이미지 사진 저장·공유·복사 | API 연결과 빌드 확인. 사진 권한별 성공·실패, 공유 시트, 복사 실제 조작 미검증 |
| Reduce Motion | 애니메이션 분기 구현. 접근성 설정에서 실제 재생 미검증 |
| iPhone Instagram Stories·Threads | 실기기와 SNS 앱이 필요한 별도 QA |

## 화면과 실제 렌더 결과

스크린샷은 iPhone 17 Pro / iOS 26.4의 별도 `com.sanghyuk.VerseGarden.ActivityQA` 임시 앱에서 촬영했다. 합성 기록과 화면에 필요한 환경 객체를 주입했고 공유 화면의 계정 진입 제한을 임시 QA 사본에서 해제했다. 구현 브랜치의 앱에는 이 QA 우회나 합성 기록을 추가하지 않았다. 따라서 화면 캡처는 실제 계정 인증·저장·공유 성공의 증거로 사용하지 않는다.

- [정원 화면](activity-share-v1-evidence/garden.png)
- [축하 화면](activity-share-v1-evidence/celebration.png)
- [공유 화면](activity-share-v1-evidence/share.png)
- [정사각형 실제 이미지](activity-share-v1-evidence/exports/card-0-theme-0-square.png)
- [Stories 실제 이미지](activity-share-v1-evidence/exports/card-0-theme-0-stories.png)
- [Bloom 실제 이미지](activity-share-v1-evidence/exports/card-2-theme-1-square.png)
- [월간 실제 이미지](activity-share-v1-evidence/exports/card-5-theme-0-square.png)
- [픽셀 크기 검증 결과](activity-share-v1-evidence/exports/result.txt)
- [계산 회귀 로그](activity-share-v1-evidence/regression.log)
- [빌드 결과](activity-share-v1-evidence/build.log)

## 제한과 다음 단계

Hevy 참고 이미지 자체는 이번 첨부에 없어 텍스트로 요구된 페이지·배경·액션 구조를 적용했다. 꽃은 시스템 글꼴의 꽃 기호를 사용한다. 불변 날짜 키로 기존 기록을 재해석하는 데이터 마이그레이션은 도입하지 않았다. 공유 화면은 진입 시점의 통계 스냅샷을 사용한다.

Xcode UI 자동화 도구는 활성 xcode-select 경로가 CommandLineTools여서 접근성 계층 수집에 실패했다. 빌드와 simctl은 명령별 DEVELOPER_DIR를 지정해 실행했다. 명령별 개발자 경로를 사용해 스크린샷과 렌더 파일을 확보했다. 직접 컴퓨터 제어에서도 Simulator 앱이 접근 가능한 앱으로 제공되지 않았다. UI 제스처와 실제 인증 세션 통합을 검증 완료로 보고하지 않는다. 새 읽기 완료 버튼의 실제 조작도 미검증이다.

다음 단계는 격리된 테스트 계정에서 정상 저장·삭제·재로그인·동기화·사진 권한별 공유를 위 QA 표대로 검증하고, iPhone에서 Instagram Stories·Threads 게시 흐름과 안전 영역을 확인하는 것이다. 정식 저장소의 기존 미커밋 App·DeepLink 작업과 이번 브랜치를 통합할 때 루트 모달 및 계정 세션 동작을 함께 확인해야 한다.
