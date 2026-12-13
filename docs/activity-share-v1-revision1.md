# Activity & Share V1.0 Manual QA UI/UX Revision 1

2026년 12월 13일, `codex/activity-share-v1` 작업공간에 수정했다. 실행 환경은 기존 `iPhone 18 Pro — VerseGarden QA` / iOS 27.2이며 로컬 Firebase demo 프로젝트를 사용한다. 실제 계정 A의 앱을 업데이트해 다시 실행했다.

## 이번 수정 파일

| 파일 | 변경 내용 |
| --- | --- |
| VerseGarden/Views/BibleReaderView.swift | 상세 Sheet의 신규 읽기 완료 버튼·완료 상태·명시적 완료 이벤트 제거, 기존 Bible 상세 화면 코드로 복원 |
| VerseGarden/Views/VerseDetailView.swift | 신규 읽기 완료 툴바·명시적 완료 이벤트 제거, 기존 상세 화면 코드로 복원 |
| VerseGarden/Models/GardenActivity.swift | 읽기 유형을 연속 활동 대상에서 제외하고 기존 성장 활동 판정 재사용 |
| VerseGarden/Services/GardenActivityStore.swift | 저장소 연속 기록에서도 읽기 제외, 레거시 중복 판정 복원 |
| VerseGarden/Views/GardenShareView.swift | 기본 첫 카드·정사각형, 비율 선택, 미리보기 크기, 고정 하단 액션, 통계 카드 개선, 복사 버튼 제거 |
| VerseGarden/Views/GardenCelebrationView.swift | 공유 진입 시 특정 카드를 지정하던 인자 제거 |
| VerseGarden/Views/GrassView.swift | 두 공유 진입점의 카드 지정 제거, 독립 꽃 범례, 집계 안내 문구 수정 |
| scripts/tests/GardenTimelineRegression.swift | 읽기 제외·네 유효 활동 인정·과거 읽기 로그 보존 회귀 검증 |

## 읽기와 데이터 영향

일반 연속 활동은 말씀 저장·필사·독립 기도·QT를 인정한다. 전체 달성은 필사·독립 기도·QT 모두 1회 이상이다. 기존 `verseRead` 및 과거 `confirmed-read:` 로그는 로컬 데이터에 보관하며 새 연속 기록에서 제외한다. 기존 Bible의 열람 로그는 기존 동작과 조회 경로를 따른다. Codable·SwiftData 저장 모델과 UID별 저장 키를 그대로 사용한다.

계정 A의 앱 데이터 컨테이너를 업데이트 전에 `/tmp/vg-revision1/app-data-before`에 백업했다. 이전 로컬 Firestore 프로세스가 남아 있어 최신 데이터를 직접 export하고 `/tmp/vg-revision1/firebase-before`에 보관한 뒤 동일 데이터로 로컬 서버를 복구했다. 업데이트 후 실제 홈에서 기존 기도·QT 완료 및 활동 2회가 표시되는 것을 확인했다. 실제 필사 저장은 이번 QA에서 실행하지 않았다.

## 공유 화면

모든 새 진입은 `.daily`로 시작한다. 전체 달성 이전에는 Bloom을 제외해 실제 계정 A에서 5개 카드 중 첫 카드가 표시된다. 카드 선택은 enum 태그로 관리하며 조건부 목록 변경 시 유효한 첫 카드로 보정한다. 테마·비율 상태는 카드 선택 상태와 독립적이다. 재진입 기본값은 정사각형이다.

이미지 비율은 아이콘·체크 표시가 있는 정사각형 1:1과 스토리 9:16 버튼으로 선택한다. 카드 전용 렌더러와 출력 해상도 1080×1080, 1080×1920을 사용한다. 미리보기는 화면의 가용 크기에 맞춰 동일 비율로 축소하고 경계선·그림자로 앱 배경과 구분한다.

페이지 인디케이터와 카드 이름, 비율 선택, 배경 선택 순서로 배치했다. 하단에는 Safe Area에 고정된 이미지 저장 Secondary 버튼과 딥그린 공유하기 Primary 버튼을 배치했다. 가로 너비 350pt 미만 또는 접근성 Dynamic Type에서는 세로 배치한다. 스토리 화면에서 배경 선택 등 본문 컨트롤은 필요에 따라 스크롤해서 접근한다.

활동 요약 복사 버튼과 전용 복사 코드를 제거했다. 기존 일일 통계 카드에 기준 날짜·필사/기도/QT 횟수·두 연속 일수를 넣고, 공통 브랜드·@verse5arden을 함께 렌더링한다. 카드 이미지의 글자 크기는 고정 기준으로 렌더링하며 앱 조작 UI는 Dynamic Type에 대응한다.

## 정원 통계 위치

정원의 기존 잔디 카드와 선택 날짜 요약 아래에 범례, 큰 공유 CTA, 루틴 요약 순서다. 루틴 요약 첫 행 왼쪽에 연속 활동, 오른쪽에 총 기록이 있다. 그다음 행에 연속 전체 달성이 전체 너비로 표시된다. 그 아래는 활동일·이번 달 기록이다. 이번 수정은 이 통계 위치를 유지한다.

색상 범례는 적음 → 기존 다섯 색상 단계 → 많음 순서이며, 전체 달성 꽃과 필사·기도·QT 완료 설명은 다음 줄에 독립적으로 표시한다.

## 실제 확인한 결과

| 확인 항목 | 결과 |
| --- | --- |
| 실제 앱 Debug Simulator 빌드 | 통과, Xcode Simulator 서명 포함 |
| 계산·레거시 로그·날짜 경계·축하 이력 회귀 | 테스트 실행 통과 |
| A 계정 기도·QT 보존 | 실제 홈에서 각각 완료, 활동 2회 확인 |
| 기존 작은 공유 버튼의 최초 카드 | 실제 조작으로 하루의 기록·카드 1/5·정사각형 확인 |
| 큰 공유 CTA의 최초 카드 | 실제 조작으로 하루의 기록·카드 1/5·정사각형 확인 |
| 독립 꽃 범례·통계 위치 | 실제 정원 접근성 계층에서 확인 |
| 정사각형 이미지 저장 | 실제 저장 버튼 및 성공 안내 확인, Photos.sqlite에서 1080×1080 확인 |
| 스토리 이미지 저장 | 실제 비율 선택·저장 버튼·성공 안내 확인, Photos.sqlite에서 1080×1920 확인 |
| 스토리 하단 액션 접근 | 실제 화면에서 두 버튼 표시·저장 버튼 실행 확인 |
| 기본 공유 시트 | 실제 공유 버튼을 눌러 iOS 공유 시트 표시 확인 |
| 복사 버튼 제거 | 실제 공유 화면과 소스에서 확인 |
| 한국어 키보드 | 실제 설정에서 한국어·영어·이모지 등록 확인, 한국어 화면 키보드 활성화·자모 키 표시 확인 |

## 한국어 입력 확인 범위

필사 화면 소스에서 한글을 차단하는 키보드 타입이나 입력 제한은 발견하지 않았다. Simulator는 하드웨어 키보드 연결 상태이며 마지막 입력기가 영어로 선택되어 있었다. Mac에도 한국어 두벌식 입력기가 등록되어 있다.

Device Hub의 Device → Keyboard → Toggle Software Keyboard를 실행하고, 화면 키보드의 지구본(Next keyboard)을 눌러 한국어 자모 키가 표시되는 것을 확인했다. 설정값 `KeyboardLastUsed`는 `ko_KR@sw=Korean;hw=Automatic`으로 전환되었다. Keyboard Capture도 활성화했다. 이후 한글 조합 입력과 정확한 본문 입력·완료 저장은 추가 수동 검증이 필요하다. 완료 조건과 필사 정확도 계산 코드는 기존 구현을 사용한다.

## 추가 수동 검증

- 실제 손가락/마우스 스와이프로 카드 이동과 페이지 표시 일치
- 첫 카드 이외의 위치에서 테마·비율 변경 후 선택 유지
- 크림·딥그린·화이트 전환과 개선된 일일 통계 카드의 모든 수치·줄바꿈
- 작은 iPhone 화면과 접근성 글자 크기에서 세로 액션·스크롤 접근
- 한국어 자모 조합·띄어쓰기·필사 정상 저장과 전체 달성 전환
- 실제 계정 전환 중 공유 데이터 보호와 기존 아멘 애니메이션 재생
- 실제 iPhone의 Instagram·Threads 게시 흐름

위 항목은 이번에 실제 조작 완료로 보고하지 않는다. CUA의 카드 스와이프 시도는 페이지 변화가 확인되지 않아 검증 완료 항목에 포함하지 않았다.

## 증거

- [빌드 결과](activity-share-v1-revision1-evidence/build.log)
- [회귀 테스트](activity-share-v1-revision1-evidence/regression.log)
- [실제 공유 화면](activity-share-v1-revision1-evidence/share-square.png)
- [실제 기본 공유 시트](activity-share-v1-revision1-evidence/share-sheet.png)
- [사진 보관함 정사각형 이미지](activity-share-v1-revision1-evidence/saved-1080x1080.JPG)
- [사진 보관함 스토리 이미지](activity-share-v1-revision1-evidence/saved-1080x1920.JPG)
