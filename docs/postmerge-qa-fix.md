# Post-Merge QA Fix — 2026-12-15

최신 상태: 개발자가 수정 후 13개 항목의 수동 QA를 완료하고 기능·디자인을 최종 승인했다. 아래 검증/미검증 목록은 수정 당시 Codex 작업 범위 기록이며 최신 동결 범위는 activity-share-v1-final-freeze.md를 따른다.

HEAD는 d968f5dddc6be3b516ef71621f49d08e861cc9bf 그대로다. commit/stage/push/운영 변경/배포는 하지 않았다. 수정 전 서버 백업은 `${PRIVATE_QA_ROOT}/backups/20261215-081551-00c1`이다. 기기 데이터와 기존 소스 보존 사본은 `${PRIVATE_RECOVERY_ROOT}/postmerge-20261215`에 있다. 기존 081018-9e23 / 081104-7d78 백업도 보존했다.

## P0 원인과 위험

기존 AppDelegate는 VG_ACCOUNT_DELETION_EMULATOR=1일 때만 fake demo 옵션으로 초기화하고, 없으면 FirebaseApp.configure()로 앱의 운영 plist를 읽었다. LocalQAOnly constructor도 두 QA 환경 변수가 모두 없으면 즉시 return했다. Scheme 환경 변수는 앱 아이콘 실행에 전달되지 않는다. 따라서 Xcode 실행은 demo+loopback, 아이콘 실행은 표준(운영) 설정을 선택하는 결함이었다.

같은 Bundle ID라도 Firebase googleAppID가 달라지면 SDK Keychain service 이름(firebase_auth_<googleAppID>)이 달라진다. 이는 아이콘 실행의 로그인 화면 및 Xcode 재실행 시 이전 인증 복원을 설명한다. SDK의 useEmulator는 requestConfiguration의 host/port를 변경하며 Keychain을 삭제하지 않는다. 서버 데이터 유실이나 비밀번호 변경을 원인으로 보지 않았다.

운영 연결이 가능한 기존 코드 경로는 확인했다. 과거 운영 요청이 실제 전송됐는지는 확인하지 않았으며, 이를 검증하려고 운영 로그인 요청을 보내지 않았다.

## P0 수정

- LocalQA 빌드 구성을 프로젝트/앱/Widget의 Debug 기반으로 추가했다. Swift LOCAL_QA, ObjC VG_LOCAL_QA로 QA 경로를 빌드 시 고정한다.
- 로컬 scheme의 Run/Test/Analyze는 LocalQA를 사용하고 기존 Run 환경 변수는 제거했다.
- 영구 경로 config/LocalQA-Info.plist의 환경/기기/loopback 정보를 앱 Info.plist에 포함한다. QA 산출물에서는 운영 GoogleService-Info.plist를 제외한다. 메타데이터 부재·잘못된 값은 차단하며 운영 fallback은 없다.
- FirebaseBootstrap은 LocalQA에서 반드시 fake demo 옵션 → Auth/Firestore/Functions Emulator 순서로 설정한다. Auth listener는 기존처럼 초기화 이후 연결한다.
- Bundle ID, App Group, default Firebase app 이름, 기존 fake googleAppID, 서명/Keychain entitlement 계약은 그대로다. 앱을 제거하거나 데이터/Keychain을 초기화하지 않고 업데이트했다. UID 마이그레이션은 없다.
- 로컬 DEBUG constructor는 환경 변수가 아니라 포함된 메타데이터로 서버 준비·전용 기기·환경 ID를 확인한다. 오류 시 Firebase 초기화 전에 exit 78이며 DNS/프록시/remote redirect를 쓰지 않는다.
- 서버 중단 후 실행 중인 앱에서 발생하는 Auth networkError는 LocalQA 서버 연결 안내로 구분한다. 잘못된 비밀번호/invalidCredential 메시지는 그대로다. 일반 Debug/Release는 기존 표준 초기화를 유지한다.

QA 서버 구조와 데이터 모델은 재구축하지 않았다. qa.py의 scheme/metadata 검증만 새 빌드 구성에 맞췄고 정상 export/import로 재시작했다.

## P1 원인과 수정

사진 권한 Alert 후 scenePhase가 active가 되면 기존 foreground sync가 UserProfileStore.syncProfile을 호출한다. 이 함수는 같은 계정에서도 loadedUserID=nil/isLoadingProfile=true로 바꿨고 AppRootView는 이를 로딩 화면으로 전환했다. 그 결과 RootTabView 전체가 제거됐다가 다시 생성되어 선택 탭이 홈으로 초기화되고 공유 화면과 Task의 화면 상태가 사라지는 경로가 있었다. Auth UID 이벤트가 같아도 프로필 갱신만으로 발생할 수 있다.

이미 해결된 기존 App의 onReceive→onChange UID 관찰 수정은 유지했다. 이 수정은 publisher 재구독의 동일 UID 재전달을 막지만, active 시 프로필 조회에서 화면을 제거하는 문제까지 해결하지는 않았다.

이제 현재 계정에서 이미 조회된 프로필은 refresh/일시적 실패 동안 유지하고, 초기 미해결 프로필만 로딩 화면으로 표시한다. 계정 변경·새 로그인 세대·삭제 차단에서는 기존처럼 프로필과 세션을 비워 이전 계정 노출을 막는다. RootTabView가 유지되므로 공유 카드·비율·배경·닉네임 표시 State와 사진 저장 Task가 유지되는 구조다.

GardenShareView의 권한 요청/이미지 저장/성공 Alert/거부 안내 코드는 변경하지 않았다. 공유 카드 6종, 축하·아멘 연출, 말씀 Sheet, 미래 월 이동 제한도 변경하지 않았다.

두 문제는 같은 원인이 아니다. P0는 QA 실행 환경 선택, P1은 일반 앱에도 해당하는 프로필 갱신 시 루트 화면 수명 문제다.

## 변경 파일

- VerseGarden.xcodeproj/project.pbxproj: LocalQA 구성만 추가
- VerseGarden/VerseGardenApp.swift: FirebaseBootstrap 호출과 캐시된 프로필의 루트 유지. 기존 미커밋 인증 관찰 수정 보존
- VerseGarden/Services/FirebaseBootstrap.swift: 초기화 분기 분리
- VerseGarden/Services/LocalQAConfiguration.swift: QA 메타데이터 검증/연결 오류 안내
- VerseGarden/ViewModels/AuthViewModel.swift: networkError 안내 분기
- VerseGarden/ViewModels/UserProfileStore.swift: 같은 세션의 해결된 프로필 refresh 유지
- scripts/tests/LocalQAConfigurationRegression.swift, run_qa_configuration.sh: 두 빌드 모드/환경 변수 독립성/잘못된 메타데이터 차단
- scripts/tests/account-isolation/SharedStoreRegression.swift: refresh/실패 시 프로필 유지와 새 로그인 세대의 stale 응답 거절
- 공용으로 선별할 항목: LocalQAOnly/VGLocalQAGuard.m와 LocalQA scheme. 비공개 항목: 사용자 scheme 및 QA 폴더의 config/LocalQA-Info.plist·qa.py·검증 도구·README·사진 권한 재설정 command

DeepLink는 기존 주석 변경 그대로이며 이번 수정에서 내용 해시가 바뀌지 않았다. App의 기존 인증 관찰 hunk도 그대로 유지했다. 관련 없는 Xcode Cloud/성능 감사 작업은 변경하지 않았다.

## 검증 결과

- LocalQA / 일반 Debug / Release Simulator 빌드 성공. LocalQA/Release에는 기존 iPad 앱 아이콘 경고 각각 2건이 남는다.
- QA 설정 자동 검사: Run 환경 변수 없음/반대 값에도 동일 메타데이터, 잘못된 프로젝트/host/port/기기/누락 설정 거절, QA와 일반 network 안내 분리.
- native 가드 실행 검사: 환경 변수 없음/0인 LocalQA 허용, 이전 기기·메타데이터 없음·잘못된 프로젝트·서버 중단 차단. 정상 export/import 후 기존 Auth UID 집합 유지.
- 계정 저장소 자동 검사: 기존 프로필 foreground refresh 중/실패 후 해결 상태 유지, 새 로그인 세대에서 캐시 제거 및 stale callback 거절, 기존 writing/prayer/plan 격리 유지.
- garden_share, qt_isolation 회귀 통과.
- 실제 LocalQA 산출물: 운영 Google plist 없음, 일반 Debug/Release에는 QA 메타데이터 없고 표준 Google plist 유지.
- 동일 번들/서명·Keychain·App Group 계약을 확인한 뒤 보존 설치했다.
- UI를 조작하지 않는 읽기 전용 debugger 진단에서 Run 변수 없이 localProject=true / signedIn=true 확인. 전용 Simulator를 정상 shutdown/boot한 뒤에도 같은 결과다. 직접 Xcode Command+R UI 조작은 하지 않았다.
- 개별 UID 직접 대조용 디버거 getter 진단은 유효한 값을 얻지 못했으므로 PASS로 간주하지 않았다. 서버 UID 집합 보존·소유권별 로컬 기록 해시 검증은 별도로 통과했다.
- 수정 전후 필사/기도/플랜/7개 일정/QT/축하 이력 내용 해시가 일치했다. QA A의 활성 원격 기록은 필사6·기도1·QT1·말씀 저장1=총9다. 삭제 tombstone은 기존 계약대로 집계에서 제외했다.
- git diff --check 성공. staged 파일 0개.

## 개발자 직접 재검증

1. QA시작.command → 정식 프로젝트의 VerseGarden-Local-QA (LocalQA) → Persistent QA 기기 → Command+R.
2. 앱 완전 종료 → 아이콘 실행, Simulator 재시작 → 아이콘 실행. 기존 A 로그인과 6/1/1/1, 플랜1/7·14%, 꽃·연속기록1/1 유지 확인.
3. QA사진권한재설정.command 실행 후 앱 아이콘으로 열고 공유 설정 선택 → 최초 저장 허용. 화면/카드/비율/배경/아이디 유지 및 성공 Alert 확인.
4. 다시 권한 재설정 → 거부 안내와 공유 화면 유지 확인. 명령은 해당 앱의 photos-add만 reset하며 사진·활동·계정 데이터는 삭제하지 않지만 앱이 종료될 수 있다. Codex는 권한 reset을 실행하지 않았다.
5. 서버 중단 후 새 앱 실행은 QA guard가 차단하는 것이 정상이다. QA시작.command 후 다시 실행한다.

사진 권한 실제 Alert 허용/거부, 실제 사진 쓰기와 UI 선택 상태 유지는 개발자 수동 검증이 남아 있다. 전체 기능 UI, 실기기, 운영 사용자 인증은 이번에 검증하지 않았다. 비밀번호·토큰·개인 기록 원문은 진단에 출력하지 않았다.
