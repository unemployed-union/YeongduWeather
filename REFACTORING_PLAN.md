# YeongduWeather 리팩터링 계획서

> 작성일: 2026-12-02 (KST)
> 기준 커밋: `828880b` (`main`) · 반영 커밋: `ac33b4f` (R1), `2292dff` (R2), `fc65a97` (R3), `70dc341` (R4)
> 상태: **P0 전 항목 및 P1·주요 P2 항목 리팩터링 완료** (57개 테스트 및 Release 성능·통합 빌드 통과)
> 참고 문서: `AGENTS.md`, `ARCHITECTURE.md`, `HANDOFF.md`, `WEATHER_METRICS.md`, `PERFORMANCE.md`

---

## 1. 분석 개요 및 원칙

현재 YeongduWeather는 앱·위젯·공유 모델·기상청 게이트웨이 계층 총 46개 Swift 파일(약 17,332 LOC: `Gateway/` 3,924 LOC, `Shared/` + `YeongduWeather/` + `YeongduWeatherWidget/` 13,408 LOC)로 구성되어 있으며, 핵심 기상 기능과 메인 화면 스와이프 성능 최적화가 완료된 상태다.

본 리팩터링 계획은 다음 기준을 따른다.

- **줄 수 축소 금지**: 코드 줄 수 줄이기 자체를 목표로 삼지 않으며, 압축된 표현보다 의도가 명확한 구조를 우선한다.
- **기계적 분리 금지**: 파일이 길다는 이유만으로 쪼개지 않고, 실제 변경 축(책임)과 응집도에 따라 분리 여부를 결정한다.
- **의미 기반 통합**: 동일 역할을 반복하는 코드(예: 원자적 App Group 파일 쓰기, KST 타임스탬프 포맷, 위젯 폴백 뷰)만 통합하고, 의미가 다른 코드(예: 앱 대시보드 vs 위젯 카드, 단기 vs 중기 정규화 규칙)는 억지로 공통화하지 않는다.
- **성능 최적화 무훼손**: `PERFORMANCE.md`에서 달성한 모든 수치와 구조적 보장을 회귀 없이 유지한다.

### 우선순위 기준

| 등급 | 의미 |
|---|---|
| **P0** | 오류, 데이터 경합, 보안·복원 결함 또는 유지보수에 심각한 위험이 있는 항목 |
| **P1** | 책임 분리, 중복 제거, 테스트 가능성 확보 및 가독성 개선 효과가 큰 핵심 항목 |
| **P2** | 응집도 향상·일관성 정비를 위한 선택적 개선 항목 |
| **유지** | 현재 구조가 충분히 명확·적절하거나 변경 대비 효용이 낮아 유지하는 항목 |

---

## 2. 13개 관점별 현황 요약

| # | 분석 관점 | 핵심 진단 | 관련 항목 |
|---|---|---|---|
| 1 | 과도한 책임의 View/ViewModel/Repository/Manager | `WeatherAppViewModel`(720 LOC), `WeatherSettingsView.swift`(657 LOC, 2개 상태 모델 + 3개 화면 혼재), `KMAWeatherGatewayEngine.swift`(928 LOC, Transport·Client·Actor·Validator 혼재)에 독립 변경 축이 동거 | P1-1, P1-2, P1-3 |
| 2 | 지나치게 긴 파일과 함수 | `KMAWeatherNormalizer.swift`(1,280 LOC — `buildDailyForecasts` 145줄, `buildMidTermDailyMap` 142줄 등), `KMAResponseParser.swift`(913 LOC), `ForecastDetailView.swift`(619 LOC) | P1-4, P1-5, P2-1 |
| 3 | 읽기 어려운 중첩 조건문 및 클로저 | `KMAWeatherNormalizer.buildDailyForecasts`의 오늘 상태 보완·경계일 병합, `WeatherAppViewModel.refreshCurrentLocation`의 3단 분기, `YeongduWeatherApp.backgroundTask`의 Keychain 오류 분기 | P0-2, P1-4, P1-6 |
| 4 | 복잡한 제네릭과 불필요한 추상화 | 제네릭 남용은 거의 없음(`KMAPageResponse<Item>`, `fetchAllPages<Item>`, `fetchWithSingleRewind<Value>`는 실용적 수준). 다만 외부 게이트웨이 전용 `GatewayHTTPWeatherClient`/`GatewayHTTPTransport`가 프로덕션 미사용 상태로 `KMAUpstreamTransport`와 이원화 | P2-2, 유지-2 |
| 5 | 중복된 UI 컴포넌트와 기상 데이터 처리 코드 | `HomeScreenWeatherWidgetViews`의 Small/Medium/Large 폴백 `switch` 3회 중복, `WidgetTemperatureRangeBar`와 앱 `TemperatureRangeBarView`의 범위 막대 비율 계산 중복, 4개 App Group JSON 저장소의 원자 쓰기 로직 중복 | P0-1, P1-7, P2-3 |
| 6 | API Provider 간 일관되지 않은 인터페이스 | `GatewayHTTPTransport` vs `KMAUpstreamTransport` 프로토콜 이원화, `WeatherRetryPolicy`가 `GatewayHTTPWeatherClient`에만 적용되고 프로덕션 주 경로(`EmbeddedGatewayWeatherClient`)에는 미적용 | P2-2 |
| 7 | 앱과 위젯 간 중복 코드 | Keychain 접근 가능 여부 판정·오류 분류(`YeongduWeatherApp`, `KMASettingsModel`, `WeatherWidgetTimelineAssembler`), 진단 기록(`WeatherAppViewModel`, `WeatherBackgroundRefreshManager`, `WeatherWidgetTimelineAssembler`), 기온 범위 막대 계산 | P0-2, P1-7, P2-3 |
| 8 | 날짜 및 시간대 처리 로직의 중복 | 핵심 캘린더 연산은 `KMACalendar`에 잘 집중됨. 다만 KST 타임스탬프 문자열(`ForecastDetailView.timestamp` == `WeatherSettingsView.formatDiagnosticTimestamp`), 한글 요일 배열(`ForecastDetailView.weekday` vs `WeatherPresentationFormatter`), `KMAWeatherGatewayEngine.parseRetryAfterSeconds`의 매 호출 `DateFormatter()` 생성 중복 존재 | P1-8 |
| 9 | 상태 관리 및 비동기 작업의 책임 경계 | `WeatherAppViewModel`이 UI 시트 상태·딥 링크 라우팅·권한·즐겨찾기·비동기 갱신·지연 저장을 모두 소유. `KMASettingsModel`과 `KMAWarningsState`가 View 파일 내부에 위치하며 구체 싱글턴에 직접 결합 | P1-1, P1-2 |
| 10 | 불필요한 의존성 및 사용하지 않는 코드 | `WeatherSettingsView.swift`의 `KMASettingsModel`이 `KMAJSONCoding` 대신 raw `JSONEncoder`/`JSONDecoder` 사용, `WeatherDashboardView` 상단 주석·프리뷰 외 심각한 데드 코드는 적음. `GatewayHTTPWeatherClient`는 테스트 전용(향후 외부 게이트웨이 확장용으로 의도적 유지 여부 명확화 필요) | P2-2, P2-4 |
| 11 | 오류 처리 방식의 일관성 | 저장소 `save()`/`load()`의 광범위한 `try?` 무음 실패, `WeatherAppViewModel`/`WeatherBackgroundRefreshManager`/`WeatherWidgetTimelineAssembler` 간 `WeatherLoadResult.source` 진단 기록 로직 3중 중복, `KMACredentialError` 처리 3중 분산 | P0-1, P0-2 |
| 12 | 테스트하기 어려운 구조 | `KMASettingsModel`(하드코딩된 `KMAKeychainStore`, `UserDefaults.standard`, `SystemWidgetReloadNotifier`), `KMAWarningsState`(하드코딩된 `KMAUpstreamClient`+`KMAKeychainStore`), `YeongduWeatherApp.backgroundTask` 클로저 내 Keychain·스케줄 오케스트레이션 | P0-2, P1-2 |
| 13 | 성능 최적화를 훼손할 수 있는 리팩터링 | `PagePhaseBox` 통합 회귀, `selectedPage` 동기 저장/위젯 리로드 회귀, `shortNameByID` 재결합, `WeatherAtmosphereView` `.id` 재생성, `TemperatureRangeBarView` `GeometryReader` 회귀 등 7개 금지 패턴 식별 | 섹션 6 |

---

## 3. 우선순위별 리팩터링 후보 상세

### P0 — 오류·데이터 경합·유지보수 심각 위험

#### [P0-1] App Group 파일 저장소 동시성 경합 수정 및 공통 원자 파일 저장 유틸리티 통합
- **대상 파일 및 함수**
  - `Shared/Storage/WeatherSnapshotStore.swift` — `save(_:)`, `remove(for:)`, `removeAll()`, `prune(maxAgeSeconds:maxSnapshotCount:referenceDate:)`, `WeatherRefreshDiagnosticsStore.update(_:)`
  - `Shared/Models/WeatherPreferences.swift` — `WeatherPreferencesStore.save(_:)`, `load()`
  - `YeongduWeather/Location/SavedLocationsStore.swift` — `save(_:)`, `load()`
- **현재 문제**
  1. **실제 데이터 경합(Race Condition)**: `WeatherSnapshotStore.prune()`(145–179행)이 `Self.writeLock`을 획득하지 않은 채 스냅샷 디렉터리를 순회·삭제한다. 백그라운드 갱신(`WeatherBackgroundRefreshManager.performRefresh`)이 `pruneDiskSnapshots()`를 실행하는 시점에 앱/위젯의 `save(_:)`와 경합할 수 있다.
  2. **4중 중복 + 파일 보호 불일치**: App Group 컨테이너 URL 해석, 임시 파일 생성, `.atomic` 쓰기, `replaceItemAt` 교체, `.completeFileProtectionUntilFirstUserAuthentication` 속성 설정 로직이 4개 저장소에 중복되어 있으며, `SavedLocationsStore`와 `WeatherPreferencesStore`는 `writeLock` 및 `FileProtectionType` 재적용이 일관되지 않다.
  3. **파일 I/O 오류의 무음 삼킴**: `WeatherRefreshDiagnosticsStore.update`·`WeatherAppViewModel` 등이 `try?`로 실패 원인을 구분 없이 무시한다.
- **구체적인 개선 방법**
  - `Shared/Storage/`에 내부 공통 타입 `AtomicAppGroupFileStore` (가칭, 순수 `Foundation` 기반)를 도입한다.
    - 책임: (1) App Group / fallback 경로 해석, (2) 파일 경로 단위(또는 프로세스 내) `NSLock` 동기화, (3) 임시 파일 쓰기 + `replaceItemAt`/`moveItem` + `completeFileProtectionUntilFirstUserAuthentication` 보장, (4) `KMAJSONCoding` 인코딩/디코딩 헬퍼.
  - `WeatherSnapshotStore.prune()`이 반드시 `Self.writeLock` 내부에서 실행되도록 수정한다.
  - `WeatherRefreshDiagnosticsStore`는 `WeatherSnapshotStore.swift`(541줄)에서 독립 파일 `Shared/Storage/WeatherRefreshDiagnosticsStore.swift`로 분리한다(단, `project.pbxproj`의 앱·위젯·테스트 타깃 연결을 함께 갱신).
- **예상 효과**: 백그라운드 정리와 동시 저장 간 파일 경합 제거, 잠금 상태(AfterFirstUnlock) 파일 보호 정책의 4개 저장소 완전 통일, 저장소 코드 중복 약 150줄 제거.
- **기존 기능에 미칠 영향**: 외부 API(`WeatherSnapshotStore`, `SavedLocationsStore`, `WeatherPreferencesStore`, `WeatherRefreshDiagnosticsStore`의 public 시그니처 및 JSON 파일 경로/스키마)는 100% 호환 유지.
- **변경 위험도**: **중간** (App Group 경로·권한 및 3개 타깃 공유 영역이므로 철저한 테스트 필수).
- **필요한 테스트**
  - `WeatherRepositoryAndCacheTests`: 동시 `save` + `prune` 스트레스 경합 테스트 추가, 기존 스키마 복구/단조성 병합 테스트 통과.
  - `LocationsAndDashboardViewModelTests` & `WeatherWidgetTests`: 읽기 전용 위젯 스토어 및 앱 재실행 복원 테스트 통과.
- **권장 작업 순서**: **1단계 (최우선)**.

---

#### [P0-2] 백그라운드·위젯·앱 간 Keychain 자격 확인 및 갱신 진단 기록 로직 통합
- **대상 파일 및 함수**
  - `YeongduWeather/App/YeongduWeatherApp.swift` — `.backgroundTask(.appRefresh)` 내부 (73–119행)
  - `YeongduWeather/Data/WeatherBackgroundRefreshManager.swift` — `performRefresh(...)` (103–184행)
  - `Shared/WidgetSupport/WeatherWidgetTimelineAssembler.swift` — `makeProduction(...)`의 `hasAPIKey` 클로저 (162–168행) 및 진단 기록부
  - `YeongduWeather/Features/Dashboard/WeatherAppViewModel.swift` — `recordAppLoadDiagnostics(_:)` (650–661행)
- **현재 문제**
  1. `YeongduWeatherApp.swift`의 `body` 안 `.backgroundTask` 클로저에 46줄짜리 `KMAKeychainStore().serviceKey()` 예외 분기(`missingServiceKey` vs `KMACredentialError` vs 일반 오류)와 `scheduleNextRefresh` 재예약 + `diagnosticsStore.recordFailure` 로직이 직접 박혀 있어 단위 테스트가 불가능하고, 정책 변경 시 누락 위험이 크다.
  2. `WeatherLoadResult.source`에 따라 `diagnosticsStore.recordAPISuccess` / `recordServiceError`를 기록하는 `switch` 문이 `WeatherAppViewModel`, `WeatherBackgroundRefreshManager`, `WeatherWidgetTimelineAssembler`에 3중 중복되어 있다.
- **구체적인 개선 방법**
  - `WeatherBackgroundRefreshManager`에 `handleAppRefreshTask(repository:locationsStore:credentialProvider:scheduler:diagnosticsStore:clock:)` 메서드를 추가해 `YeongduWeatherApp.swift`의 `.backgroundTask` 본문을 1~3줄 호출로 위임하고, Keychain 잠금·누락·재예약 분기를 단위 테스트 가능하게 만든다.
  - `WeatherRefreshDiagnosticsStore`에 `recordLoadResult(_ result: WeatherLoadResult, actor: WeatherRefreshActor, at date: Date)` 메서드를 추가해 3곳의 동일한 `switch result.source` 진단 기록 로직을 단일화한다.
- **예상 효과**: 백그라운드 Keychain 잠금/누락 시 재예약 누락 버그 원천 차단, 앱 진입점(`YeongduWeatherApp`) 단순화, 진단 기록 일관성 확보 및 테스트 커버리지 확장.
- **기존 기능에 미칠 영향**: 동작 동일(특히 Keychain 미등록 시 재예약 중단, 잠금 시 재예약 유지 및 `KEYCHAIN_UNAVAILABLE` 기록 정책 100% 보존).
- **변경 위험도**: **낮음~중간**.
- **필요한 테스트**
  - `WeatherWidgetTests`의 기존 백그라운드 갱신·Keychain 잠금 테스트 유지 + `handleAppRefreshTask`에 대한 누락/잠금/성공 3가지 결정적 단위 테스트 추가.
- **권장 작업 순서**: **1단계 (P0-1 직후)**.

---

### P1 — 책임 분리, 중복 제거, 테스트 가능성 및 가독성 개선

#### [P1-1] `WeatherAppViewModel`의 보조 책임 분리 (딥 링크 라우터·현재 위치 해석 정책 정리)
- **대상 파일 및 함수**
  - `YeongduWeather/Features/Dashboard/WeatherAppViewModel.swift` (720 LOC) — `handleDeepLink(_:)` (156–209행), `refreshCurrentLocation(...)` (533–648행), `favorites` CRUD (362–409행), `scheduleSelectedPagePersistence` / `flushPendingSelectionPersistence`
- **현재 문제**
  - 단일 클래스(720줄)가 (1) 즐겨찾기 목록 편집/정규화, (2) 현재 위치 권한 복구 및 5분 캐시 재사용 판단, (3) 페이지별 날씨 조회 및 디바운스/지연 저장, (4) 위젯 딥 링크 URL 파싱 및 `LockScreenWeatherMetric → ForecastDetailTopic` 매핑, (5) 사용자 단위 설정 변경을 모두 담당한다.
  - 특히 `refreshCurrentLocation`은 115줄에 달하며 권한 확인·5분 재사용 빠른 경로·행정명 병합·위젯 리로드·실패 시 마지막 위치 폴백이 한 함수에 중첩되어 흐름을 파악하기 어렵다.
- **구체적인 개선 방법**
  - **과도한 다중 ViewModel 쪼개기는 금지**(SwiftUI `@Observable` 바인딩 복잡도 증가 및 성능 회귀 위험). `WeatherAppViewModel`을 단일 조정자(Coordinator/ViewModel)로 유지하되, 순수 로직과 하위 책임을 명확히 추출한다:
    1. `LockScreenWeatherMetric → ForecastDetailTopic` 및 `URL → (WeatherPageSelection, ForecastDetailTopic?)` 해석 로직을 `Shared/DeepLink/WeatherDeepLink.swift` (또는 내부 `DashboardDeepLinkResolver`)의 순수 함수로 분리.
    2. `refreshCurrentLocation`을 3개의 의도가 드러나는 private 헬퍼(`tryReuseFreshCurrentLocation`, `mergeResolvedLocationContext`, `fallbackToLastKnownLocationWeather`)로 분해.
    3. `WeatherAppViewModel` 내부를 응집된 `extension` 단위(`Favorites`, `Refresh`, `DeepLink`)로 정리하거나 파일 내 명확한 경계로 구분.
  - **필수 보존 제약**: `PagePhaseBox` 페이지별 격리, `@ObservationIgnored` 내부 상태, `scheduleSelectedPagePersistence`(350ms), `scheduleSelectionAutoRefresh`(180ms), `currentLocationReuseInterval`(5분), `OSSignposter`는 그대로 유지한다.
- **예상 효과**: `refreshCurrentLocation`과 `handleDeepLink`의 가독성 대폭 향상, 딥 링크 매핑의 순수 단위 테스트 용이성 확보, ViewModel 변경 시 부수효과 축소.
- **기존 기능에 미칠 영향**: public 프로퍼티·메서드 시그니처 변경 없음.
- **변경 위험도**: **중간** (스와이프 성능 핵심 경로 포함 — `measureDashboardSwipePerformanceMetrics` 검증 필수).
- **필요한 테스트**
  - `LocationsAndDashboardViewModelTests` 전체 + `WeatherWidgetTests.appTriggersWidgetReloadAndValidatesDeepLinks` + `measureDashboardSwipePerformanceMetrics` (Release/Debug).
- **권장 작업 순서**: **2단계**.

---

#### [P1-2] `WeatherSettingsView.swift`에서 상태 모델(`KMASettingsModel`, `KMAWarningsState`) 분리 및 의존성 주입 도입
- **대상 파일 및 함수**
  - `YeongduWeather/Features/Settings/WeatherSettingsView.swift` (657 LOC) — `KMASettingsModel` (195–262행), `KMASetupView` (264–577행), `KMAWarningsContent` / `KMAWarningsState` (579–657행)
- **현재 문제**
  1. 설정 화면(`WeatherSettingsView`), 온보딩/키 등록 화면(`KMASetupView`), 키 관리 상태 모델(`KMASettingsModel`), 전국 기상특보 화면 및 상태(`KMAWarningsContent`, `KMAWarningsState`) 5개 독립 컴포넌트가 하나의 657줄 파일에 섞여 있다. 특히 `KMAWarningsContent`와 `KMAWarningsState`는 `ForecastDetailView`에서도 직접 참조되어 설정 모듈에 불필요하게 결합되어 있다.
  2. `KMASettingsModel`이 `KMAKeychainStore()`, `UserDefaults.standard`, `SystemWidgetReloadNotifier()`를 프로퍼티에 직접 생성해 단위 테스트가 불가능하다. 또한 `KMAJSONCoding` 대신 raw `JSONDecoder()`/`JSONEncoder()`를 사용한다.
  3. `KMAWarningsState`도 `KMAUpstreamClient(credentialProvider: KMAKeychainStore())`를 하드코딩해 모킹 테스트가 불가능하다.
- **구체적인 개선 방법**
  - 책임별로 응집된 파일 분리:
    - `YeongduWeather/Features/Settings/KMASettingsModel.swift`: `KMASettingsModel` 이동 + `keychain`, `userDefaults`, `appGroupDefaults`, `widgetReloader` 기본값 있는 생성자 주입 + `KMAJSONCoding` 통일.
    - `YeongduWeather/Features/Settings/KMASetupView.swift`: 온보딩·API 키 검증/등록 UI 분리 (`WeatherSettingsView`와 `YeongduWeatherApp`이 공유).
    - `YeongduWeather/Features/ForecastDetail/KMAWarningsView.swift` (또는 `Features/Warnings/`): `KMAWarningsState`(주입 가능한 `bulletinsFetcher` 클로저/프로토콜) 및 `KMAWarningsContent` 분리.
  - `WeatherSettingsView.swift`는 단위 설정·백그라운드 진단·설정 목록 화면에만 집중한다.
- **예상 효과**: 설정·키등록·특보 3개 도메인의 경계 명확화, `KMASettingsModel`과 `KMAWarningsState`의 결정적 단위 테스트 가능, `ForecastDetailView → Settings` 역방향 의존성 제거.
- **기존 기능에 미칠 영향**: UI·환경 키(`\.kmaSettings`)·UserDefaults 키(`kma-connection-report-v1`) 완전 유지.
- **변경 위험도**: **낮음** (순수 파일 분리 + 기본값 주입, 단 `project.pbxproj` 파일 등록 필요).
- **필요한 테스트**
  - `KMASettingsModel` 키 저장/삭제/잠금 복구/위젯 플래그 동기화 신규 단위 테스트 추가.
  - `KMAWarningsState` 성공/실패 시 마지막 정상 목록 유지 신규 단위 테스트 추가.
- **권장 작업 순서**: **2단계**.

---

#### [P1-3] `KMAWeatherGatewayEngine.swift`의 4개 책임 분리 (Transport · UpstreamClient · GatewayEngine · ConnectionValidator)
- **대상 파일 및 함수**
  - `Gateway/Client/KMAWeatherGatewayEngine.swift` (928 LOC)
    - `KMAUpstreamTransport` / `URLSessionKMATransport` / `NoKMARedirects` (5–74행)
    - `KMAWarningBulletin` / `KMAUpstreamClient` (75–384행)
    - `KMAWeatherGatewayEngine` actor (387–814행)
    - `KMAPortalAPI` / `KMAConnectionStatus` / `KMAConnectionReport` / `KMAConnectionValidator` (816–928행)
- **현재 문제**
  - 네트워크 전송 계층(`URLSession`·리디렉션 차단), 기상청 8개 오퍼레이션 페이지 순회 클라이언트(`KMAUpstreamClient`), 슬롯 캐싱·1회 되감기·동시 요청 합치기 액터(`KMAWeatherGatewayEngine`), 포털 키 연결 검증기(`KMAConnectionValidator`)가 928줄 단일 파일에 공존한다.
  - 변경 원인이 전혀 다른 4개 영역(HTTP 정책 vs 기상청 URL 규격 vs 동시성/캐싱 vs 온보딩 키 검증)이 한 파일에 묶여 코드 탐색과 리뷰가 어렵다.
- **구체적인 개선 방법**
  - 실제 책임 단위로 3개 파일로 분리 (기계적 분할 금지 — `KMAUpstreamTransport`와 `KMAUpstreamClient`는 HTTP 호출 단위로 응집):
    1. `Gateway/Client/KMAUpstreamClient.swift`: `KMAUpstreamTransport`, `URLSessionKMATransport`, `NoKMARedirects`, `KMAWarningBulletin`, `KMAUpstreamClient`
    2. `Gateway/Client/KMAWeatherGatewayEngine.swift`: `KMAWeatherGatewayEngine` actor (회차 선택·1회 되감기·슬롯 캐시·부분 갱신 오케스트레이션)
    3. `Gateway/Client/KMAConnectionValidator.swift`: `KMAPortalAPI`, `KMAConnectionStatus`, `KMAConnectionReport`, `KMAConnectionValidator`
- **예상 효과**: 게이트웨이 계층 탐색 속도 향상, 키 검증 로직과 예보 수집 엔진의 변경 충돌 제거.
- **기존 기능에 미칠 영향**: 타입·메서드 시그니처 100% 동일.
- **변경 위험도**: **낮음** (`project.pbxproj`의 앱·위젯·테스트 타깃 연결만 정확히 일치시키면 무위험).
- **필요한 테스트**
  - `KMABaseTimeAndBoundaryTests`, `WeatherRepositoryAndCacheTests`, `WeatherWidgetTests` 전체 통과 + 앱·위젯 Release 빌드 확인.
- **권장 작업 순서**: **3단계**.

---

#### [P1-4] `KMAWeatherNormalizer.swift`의 대형 병합 함수 분해 및 도메인 단위 정리
- **대상 파일 및 함수**
  - `Gateway/Normalization/KMAWeatherNormalizer.swift` (1,280 LOC)
    - `buildCurrentConditions` (488–597행, 110줄)
    - `buildMergedSlot` (665–777행, 113줄)
    - `buildDailyForecasts` (804–947행, 144줄)
    - `buildShortTermDailyMap` (949–1056행, 108줄)
    - `buildMidTermDailyMap` (1058–1198행, 141줄)
- **현재 문제**
  - 기상청 데이터 정규화의 모든 규칙(버킷 파싱, 실황 하늘 보완, 초단기+단기 시간별 병합, 오늘 TMN/TMX 02시 회차 보완, 단기+중기 경계일 병합, 오전/오후 조건 요약)이 1,280줄 단일 `enum`에 집중되어 있고, 각 함수가 110~145줄에 중첩된 `if`/`switch`/클로저를 포함해 한 번에 읽기 어렵다.
  - 특히 `buildDailyForecasts`는 (a) 오늘 상태의 초단기/실황 폴백 생성(826–853행), (b) 단기-중기 경계일 병합(872–920행), (c) 섹션 가용성 상태 판정(929–946행) 3단계가 한 함수에 섞여 있다.
- **구체적인 개선 방법**
  - **병합 정책·우선순위·결측 처리 로직은 1비트도 바꾸지 않고** 읽기 쉬운 단계별 순수 함수로 분해:
    - `buildDailyForecasts` → `supplementTodayConditionIfNeeded(...)`, `mergeBoundaryDay(short:mid:grid:region:)`, `resolveDailySectionAvailability(...)`
    - 파일은 `KMAWeatherNormalizer.swift`(진입점·실황·시간별)와 `KMAWeatherNormalizer+Daily.swift`(일별 단기·중기 병합 및 반일 요약) 정도로만 응집도 기준 2분할(지나친 파편화 금지).
- **예상 효과**: 가장 빈번히 점검되는 기상 병합 규칙(체감온도·TMN/TMX·경계일 해상도)의 가독성과 유지보수성 대폭 향상.
- **기존 기능에 미칠 영향**: 입출력 `WeatherSnapshot` 100% 동일.
- **변경 위험도**: **중간** (핵심 기상 병합 로직이므로 기존 결정적 테스트 전면 검증 필수).
- **필요한 테스트**
  - `WeatherNormalizationAndMergeTests` 전체(정읍시 24시간 체감온도, 10일 일별 병합, 당일 TMN/TMX 02시 보완, 중기 실패 폴백 등) + `GridAndCatalogTests`.
- **권장 작업 순서**: **3단계**.

---

#### [P1-5] `ForecastDetailView.swift`의 표시 계산·출처 수집 로직을 `ForecastDetailData`로 이동
- **대상 파일 및 함수**
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailView.swift` (619 LOC) — `representativeReading(for:on:)` (422–438행), `valueText(for:in:)` (439–457행), `provenances(for:)` (535–560행), `emptyMessage(_:day:)` (566–574행), `formatted(_:metric:)` (576–579행), `timeLabel(for:metric:)` (581–585행)
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailData.swift` (470 LOC)
- **현재 문제**
  - `ForecastDetailView`가 순수 SwiftUI 레이아웃 외에 대표 측정값 선택, 지표별 문자열 변환, 출처(`DataProvenance`) 중복 제거 수집, 중기/결측 빈 상태 문구 생성 등 데이터·프레젠테이션 로직을 직접 수행한다.
  - 이 때문에 해당 규칙들을 View 렌더링 없이 단위 테스트하기 어렵고, `ForecastDetailView.swift`가 619줄까지 비대해졌다.
- **구체적인 개선 방법**
  - `representativeReading`, `valueText`, `provenances(for:)` 같은 순수 계산 메서드를 `ForecastDetailDay` / `ForecastDetailData` (데이터 계층)로 이동하고, `ForecastDetailView`는 결과만 바인딩한다.
  - 날짜·타임스탬프·요일 포맷은 `[P1-8]`의 `WeatherPresentationFormatter` 공용 메서드로 위임한다.
- **예상 효과**: 상세 화면의 View/Data 경계 명확화, 출처 수집 및 대표값 선택 로직의 직접 단위 테스트 가능, `ForecastDetailView` 가독성 개선.
- **기존 기능에 미칠 영향**: UI·접근성 식별자·체감온도 출처 구분 표시 100% 유지.
- **변경 위험도**: **낮음**.
- **필요한 테스트**
  - `WeatherNormalizationAndMergeTests`의 상세 차트·체감온도 테스트 + 대표값/출처 수집 단위 테스트 추가.
- **권장 작업 순서**: **4단계**.

---

#### [P1-6] `KMAResponseParser.swift`의 DTO 정의와 디코더/오류 파서 분리
- **대상 파일 및 함수**
  - `Gateway/Parsing/KMAResponseParser.swift` (913 LOC)
    - 원본 응답 DTO(`FlexibleString`, `FlexibleInt`, `KMANowcastRawItem`, `KMAForecastRawItem`, `KMAMidLandRawItem`, `KMAMidTemperatureRawItem`, `KMAMidOutlookRawItem` 등 53–443행)
    - 응답 봉투/XML 오류 파서(`KMAResponseParser`, 447–603행)
    - 필드별 기상 값·단위·결측 디코더(`KMAValueDecoder`, 607–913행)
- **현재 문제**
  - 913줄 단일 파일에 (1) 공공데이터포털 JSON 스키마 DTO, (2) JSON/XML 오류 봉투 해석기, (3) 기상 물리량·정성 문자열·결측 센티넬 디코더 3개 계층이 묶여 있다.
  - 특히 `KMAMidLandRawItem`과 `KMAMidTemperatureRawItem`의 동적 키 디코딩 보조 메서드(`decodeOptionalString`, `decodeOptionalInt`, `decodeValidTemperature`)가 각 struct 내부에 반복 선언되어 있다.
- **구체적인 개선 방법**
  - `Gateway/Parsing/KMARawPayloads.swift`(DTO + 공통 `DynamicKey` 디코딩 확장), `Gateway/Parsing/KMAResponseParser.swift`(봉투 파싱·중복 제거·오류 코드 매핑), `Gateway/Parsing/KMAValueDecoder.swift`(필드별 값·단위·결측 디코더)로 책임 분리.
- **예상 효과**: 신규 기상청 API(ASOS, 자외선 등 향후 확장) 추가 시 DTO와 값 디코더를 독립적으로 확장 가능.
- **기존 기능에 미칠 영향**: 타입명·public API 100% 유지.
- **변경 위험도**: **낮음**.
- **필요한 테스트**
  - `KMABaseTimeAndBoundaryTests`, `WeatherNormalizationAndMergeTests` 전체 통과.
- **권장 작업 순서**: **3단계**.

---

#### [P1-7] 홈 화면 위젯 폴백 분기 중복 제거 및 앱-위젯 기온 범위 막대 계산 공통화
- **대상 파일 및 함수**
  - `YeongduWeatherWidget/Views/HomeScreenWeatherWidgetViews.swift` — `SmallWeatherWidgetView.body` (41–70행), `MediumWeatherWidgetView.body` (120–163행), `LargeWeatherWidgetView.body` (170–225행 추정), `WidgetTemperatureRangeBar` (465–509행)
  - `YeongduWeather/Features/Dashboard/DailyForecastCardView.swift` — `TemperatureRangeBarView` (264–335행)
- **현재 문제**
  1. `SmallWeatherWidgetView`, `MediumWeatherWidgetView`, `LargeWeatherWidgetView`가 `.needsLocationAuthorization`, `.needsAPIKey`, `.unavailable` 3개 폴백 `case`를 `HomeWidgetFallbackStateView(...)` 호출까지 포함해 3번 그대로 복붙하고 있다.
  2. `WidgetTemperatureRangeBar`와 앱의 `TemperatureRangeBarView`가 동일한 기온 범위 비율 계산(`startRatio`, `endRatio`, `activeWidth`, `startX`)을 각각 구현하고 있다(시각 스타일은 앱=풀컬러+오늘 점, 위젯=`widgetRenderingMode`+`widgetAccentable`로 의미적 차이가 있으므로 View 자체를 억지로 합치지는 말아야 함).
- **구체적인 개선 방법**
  - 홈 위젯 전용 컨테이너 `HomeWidgetStateContainer(entry:isCompact:loadedContent:)`를 도입해 3개 크기의 폴백 `switch` 중복을 단일화한다.
  - 기온 범위 막대의 순수 기하 비율 계산(`TemperatureRangeBarLayout`: `startFraction`, `endFraction`, `currentFraction`)만 `Shared/`의 작은 순수 구조체로 추출해 앱(`Canvas`)과 위젯(`Capsule` + `widgetAccentable`)이 수식을 공유하고, 렌더링 View는 각 타깃의 시각 요구에 맞게 독립 유지한다.
- **예상 효과**: 위젯 상태 문구/아이콘 변경 시 3곳 동시 수정 누락 방지, 앱-위젯 기온 범위 그래프 계산 불일치 방지.
- **기존 기능에 미칠 영향**: 홈·잠금 위젯 및 앱 일별 카드 외관 100% 동일.
- **변경 위험도**: **낮음**.
- **필요한 테스트**
  - `WeatherWidgetTests` 전체 + `TemperatureRangeBarLayout` 경계값(단일 기온, 음수 범위, 현재 기온 범위 밖 클램핑) 단위 테스트.
- **권장 작업 순서**: **4단계**.

---

#### [P1-8] KST 날짜·시각 포맷터 중복 제거 및 `DateFormatter` 매 호출 생성 제거
- **대상 파일 및 함수**
  - `YeongduWeather/DesignSystem/WeatherPresentationFormatter.swift` (325–380행)
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailView.swift` — `timestamp(_:)` (562행), `weekday(_:)` (587행), `fullDate(_:)` (591행)
  - `YeongduWeather/Features/Settings/WeatherSettingsView.swift` — `formatDiagnosticTimestamp(_:)` (529행)
  - `Gateway/Client/KMAWeatherGatewayEngine.swift` — `parseRetryAfterSeconds(from:now:)` (341행)
- **현재 문제**
  1. `ForecastDetailView.timestamp(_:)`와 `WeatherSettingsView.formatDiagnosticTimestamp(_:)`가 완전히 동일한 KST 타임스탬프 문자열(`"YYYY-MM-DD HH:mm KST"`)을 각 View 내부 private 메서드로 중복 구현하고 있다.
  2. `ForecastDetailView.weekday(_:)`가 `WeatherPresentationFormatter`와 동일한 한국어 요일 테이블을 중복 보유한다.
  3. `KMAWeatherGatewayEngine.parseRetryAfterSeconds`가 HTTP-date 파싱 시 매 호출마다 `DateFormatter()`를 새로 할당한다(비용이 크고 스레드 안전 재사용 패턴이 아님).
- **구체적인 개선 방법**
  - `WeatherPresentationFormatter`에 `timestampKST(for:)`, `koreanWeekdayKST(for:)`, `fullDateKST(for:)` 공용 메서드를 추가하고 `ForecastDetailView`·`WeatherSettingsView`의 중복 private 메서드를 제거한다.
  - `parseRetryAfterSeconds`는 `Date.ParseStrategy` 또는 `KMACalendar`의 경량 파싱 헬퍼로 교체해 반복 `DateFormatter` 할당을 제거한다.
- **예상 효과**: 앱 전반의 KST 표시 형식 단일 원천화, 불필요한 `DateFormatter` 할당 제거.
- **기존 기능에 미칠 영향**: 출력 문자열 100% 동일.
- **변경 위험도**: **매우 낮음**.
- **필요한 테스트**
  - `LocationsAndDashboardViewModelTests.formatterAndSceneThemeIntegrity`에 KST 타임스탬프·요일·전체 날짜 케이스 추가, `KMABaseTimeAndBoundaryTests`의 `Retry-After` 파싱 테스트 확인.
- **권장 작업 순서**: **2단계**.

---

### P2 — 선택적 개선

#### [P2-1] `WeatherDashboardView.swift`의 대형 보조 서브뷰 정리
- **대상 파일 및 함수**
  - `YeongduWeather/Features/Dashboard/WeatherDashboardView.swift` (648 LOC) — `WeatherDashboardView`, `LocationWeatherPageView`, `WeatherWeatherContentStack`, `CompactWeatherHeader`, `DashboardBottomNavigationBar`, `CompactHeaderMaskModifier`
- **현재 문제**
  - 대시보드 메인 셸·단일 페이지 스크롤 본문·오류/권한 안내 카드·상단 축약 헤더·하단 Liquid Glass 바가 한 파일(648줄)에 모여 있다. 또한 `WeatherWeatherContentStack`이라는 오타가 포함된 내부 타입명이 남아 있다.
- **구체적인 개선 방법**
  - 기능 변경 없이 `DashboardBottomNavigationBar`와 `CompactWeatherHeader`(+ `CompactHeaderMaskModifier`) 정도만 `Features/Dashboard/DashboardChromeViews.swift`로 분리하고, `WeatherWeatherContentStack` → `WeatherPageContentStack`으로 명칭을 명확히 정리한다.
- **예상 효과**: 대시보드 페이징 핵심 파일(`WeatherDashboardView.swift`)의 가독성 개선.
- **기존 기능에 미칠 영향**: 없음 (SwiftUI 뷰 정체성 `.id`/`.tag` 유지).
- **변경 위험도**: **낮음**.
- **필요한 테스트**: 시뮬레이터 빌드 및 `LocationsAndDashboardViewModelTests` 통과.
- **권장 작업 순서**: **4단계 (선택)**.

---

#### [P2-2] `WeatherGatewayClient`와 `KMAUpstreamTransport` 간 인터페이스·재시도 정책 역할 명확화
- **대상 파일 및 함수**
  - `YeongduWeather/Data/WeatherGatewayClient.swift` (371 LOC) — `GatewayHTTPTransport`, `URLSessionGatewayHTTPTransport`, `GatewayHTTPWeatherClient`, `EmbeddedGatewayWeatherClient`, `WeatherRetryPolicy`
  - `Gateway/Client/KMAWeatherGatewayEngine.swift` — `KMAUpstreamTransport`, `URLSessionKMATransport`
- **현재 문제**
  - 두 개의 거의 동일한 HTTP 전송 프로토콜(`GatewayHTTPTransport`와 `KMAUpstreamTransport`)이 공존하며, `GatewayHTTPWeatherClient`는 프로덕션 경로(`.directKMA`)에서는 사용되지 않고 단위 테스트(`WeatherRepositoryAndCacheTests`) 및 향후 외부 게이트웨이 전환 대비용으로만 남아 있다.
  - `WeatherRetryPolicy`는 `GatewayHTTPWeatherClient`에만 적용되어 있고 `EmbeddedGatewayWeatherClient`에는 적용되지 않아 두 공급자 경로의 오류 재시도 동작이 비대칭적이다.
- **구체적인 개선 방법**
  - **무리한 삭제 금지**: `ARCHITECTURE.md`에 향후 별도 게이트웨이 배포 옵션이 명시되어 있으므로 `GatewayHTTPWeatherClient`를 섣불리 삭제하지 않는다.
  - 대신 `KMAUpstreamTransport`와 `GatewayHTTPTransport`의 역할 차이를 주석·문서로 명시하거나, 향후 외부 게이트웨이 미사용이 확정될 때 별도 결정으로 정리한다. 단기적으로는 `EmbeddedGatewayWeatherClient`의 일시 네트워크 오류 재시도 필요성을 `KMABaseTimeCalculator`의 1회 되감기 및 기상청 일일 호출량 제한과 함께 검토해 정책을 문서화한다.
- **예상 효과**: 프로덕션 경로와 확장 대비 경로의 혼동 방지, 불필요한 API 호출 증가 예방.
- **기존 기능에 미칠 영향**: 없음.
- **변경 위험도**: **낮음**.
- **필요한 테스트**: `WeatherRepositoryAndCacheTests` 전체.
- **권장 작업 순서**: **5단계 (선택)**.

---

#### [P2-3] `LockScreenWeatherWidgetViews.swift`와 `HomeScreenWeatherWidgetViews.swift`의 미세 공통 스타일 정리
- **대상 파일 및 함수**
  - `YeongduWeatherWidget/Views/LockScreenWeatherWidgetViews.swift` (578 LOC)
  - `YeongduWeatherWidget/Views/HomeScreenWeatherWidgetViews.swift` (573 LOC)
- **현재 문제**
  - 두 파일 모두 `최고:X 최저:Y` 문자열 조립, 강수확률 텍스트 포맷, `WidgetAdaptiveWeatherSymbol` 등을 공유하거나 약간씩 다르게 작성하고 있다.
- **구체적인 개선 방법**
  - `highLowSummaryText(high:low:unit:)` 같은 순수 문자열 헬퍼만 `WeatherPresentationFormatter`로 통합한다.
  - 반면 잠금 화면 직사각형 위젯(`accessoryRectangular`)의 17pt 타이포그래피·여백은 Apple 기본 날씨 위젯과 세밀하게 맞춘 전용 레이아웃이므로 홈 화면 위젯과 뷰 컴포넌트를 합치지 않는다.
- **예상 효과**: 문구 일관성 확보 및 잠금 화면 레이아웃 회귀 방지.
- **기존 기능에 미칠 영향**: 없음.
- **변경 위험도**: **매우 낮음**.
- **필요한 테스트**: `WeatherWidgetTests.rectangularCurrentWeatherFormattingAndDeepLinkRegression`.
- **권장 작업 순서**: **4단계 (선택)**.

---

#### [P2-4] `WeatherMetricsGridView.swift` 내부 타일 계산과 뷰 빌더 가독성 정비
- **대상 파일 및 함수**
  - `YeongduWeather/Features/Dashboard/WeatherMetricsGridView.swift` (449 LOC)
- **현재 문제**
  - 9개 상세 타일의 데이터 추출 계산(예: 12시간 강수 창 탐색, 24시간 적설/낙뢰/파고 탐색)이 SwiftUI `View` 프로퍼티 내부에 인라인되어 있다.
- **구체적인 개선 방법**
  - 타일별 표시 여부·요약 계산을 `private struct MetricTileSummary` 기반 경량 헬퍼로 정리해 `body`에서 어떤 조건으로 타일이 숨겨지는지 한눈에 읽히게 개선한다(성능·레이아웃 변경 없음).
- **예상 효과**: 신규 지표(기압·자외선·일출/일몰 등 `WEATHER_METRICS.md` 후속 항목) 추가 시 확장 용이.
- **기존 기능에 미칠 영향**: 없음.
- **변경 위험도**: **매우 낮음**.
- **필요한 테스트**: 시뮬레이터 빌드 및 기존 대시보드 테스트.
- **권장 작업 순서**: **5단계 (선택)**.

---

### 유지 — 현재 구조가 적절하여 변경하지 않는 영역

| ID | 대상 파일 | 유지 판단 근거 |
|---|---|---|
| **유지-1** | `Shared/Time/KMACalendar.swift`, `Gateway/Schedule/KMABaseTimeCalculator.swift` | KST/UTC 고정 달력, 발표 회차, 배포 지연, 1회 되감기 경계 계산이 순수 함수로 깔끔하게 응집되어 있으며 단위 테스트 커버리지가 높다. |
| **유지-2** | `Shared/Location/GridCoordinate.swift`, `Shared/Location/MidTermRegionCatalog.swift` | Lambert Conformal Conic DFS 격자 변환과 기상청 공식 육상/기온 중기 코드 178종 매핑이 단일 책임으로 명확히 격리되어 있다. |
| **유지-3** | `Shared/Models/WeatherSnapshot.swift`, `Shared/Models/WeatherValues.swift` | 파일은 약 550줄이나 `WeatherSnapshot`·`ApparentTemperatureValue`(5단계 상태 + 구버전 호환 `Codable`)·정성/범위 기상 값 타입이 높은 응집도로 모여 있어 기계적 분리는 오히려 탐색 비용만 높인다. |
| **유지-4** | `YeongduWeather/Data/WeatherRepository.swift`, `WeatherCachePolicy.swift` | `actor` 기반 메모리→디스크→동시 요청 합치기(`inFlightTasks`/`inFlightWaiters`)·429 쿨다운·신선도 판단이 `ARCHITECTURE.md` 계약과 정확히 일치한다. |
| **유지-5** | `YeongduWeather/Location/DomesticLocationCatalog.swift` | 최근 성능 최적화로 `shortNameByID` / `catalogRecordsByID` / `searchableItems` 3단계 지연 로딩이 깔끔하게 분리되어 있으며 `cold_shortDisplayName_ms` 166.7배 단축을 달성했다. |
| **유지-6** | `YeongduWeather/DesignSystem/WeatherBackdrop.swift`, `WeatherTheme.swift`, `WeatherCardAndBackdrop.swift` | 시각 디자인·Reduce Motion·Low Power Mode·Reduce Transparency·Liquid Glass 폴백이 잘 캡슐화되어 있으며 불필요한 추상화가 없다. |
| **유지-7** | `YeongduWeather/Location/CoreLocationWeatherProvider.swift` | 일회성 위치 요청, 타임아웃, 정확도 검증, 한국어 역지오코딩 경계가 명확하며 프로토콜(`CurrentLocationProviding`)로 이미 테스트 가능하다. |

---

## 4. 권장 단계별 실행 로드맵

각 단계는 독립된 Git 커밋과 검증 게이트를 거치며, 대규모 일괄 변경을 피한다.

| 단계 | 포함 항목 | 목표 | 예상 위험도 |
|---|---|---|---|
| **Phase R1 (안정성·기반)** | `P0-1`, `P0-2` | `WeatherSnapshotStore.prune()` 동시성 경합 수정, App Group 원자 저장 유틸 통합, 백그라운드 Keychain/진단 기록 통합 | 중간 |
| **Phase R2 (상태·포맷 경계)** | `P1-2`, `P1-8`, `P1-1` | `KMASettingsModel`/`KMAWarningsState` 분리 및 DI 테스트화, KST 포맷 중복 제거, `WeatherAppViewModel` 딥 링크·현재 위치 헬퍼 정리 | 중간 |
| **Phase R3 (Gateway 가독성)** | `P1-3`, `P1-6`, `P1-4` | `KMAWeatherGatewayEngine`·`KMAResponseParser` 책임별 파일 분리, `KMAWeatherNormalizer` 대형 병합 함수 분해 | 낮음~중간 |
| **Phase R4 (UI 중복·가독성)** | `P1-5`, `P1-7`, `P2-1`, `P2-3` | `ForecastDetailView` 계산 로직 이동, 홈 위젯 폴백·기온 범위 수식 공통화, 대시보드 크롬 정리 | 낮음 |
| **Phase R5 (선택 정비)** | `P2-2`, `P2-4` | Gateway 전송 계층 정책 문서화, `WeatherMetricsGridView` 요약 헬퍼 정리 | 매우 낮음 |

> **참고 (`project.pbxproj` 주의사항)**: 이 저장소는 `PBXFileSystemSynchronizedRootGroup`이 아닌 명시적 파일 참조 방식을 사용한다. 새 Swift 파일을 추가하는 단계(R1, R2, R3, R4)에서는 해당 파일이 속해야 하는 타깃(`YeongduWeather`, `YeongduWeatherWidget`, `YeongduWeatherTests`)을 정확히 일치시켜야 하며, 작업 전 기존 미커밋 변경사항 보존 여부를 반드시 확인한다.

---

## 5. 기존 성능 최적화 보호 기준 (관점 13)

`PERFORMANCE.md`에서 확보한 메인 화면 좌우 스와이프 성능 개선을 훼손할 수 있는 리팩터링 안티패턴과 필수 검증 기준을 명시한다.

### 금지되는 리팩터링 패턴

1. **`PagePhaseBox` 제거 및 단일 `@Observable` 딕셔너리 회귀 금지**
   - `WeatherAppViewModel`을 "단순화"한다며 `pagePhaseBoxes`를 다시 `@Observable var pagePhases: [WeatherPageSelection: PageWeatherLoadPhase]`로 합치면, 한 지역 갱신 시 모든 형제 `LocationWeatherPageView`가 재평가되는 팬아웃(`0 → 2/2`)이 재발한다.
2. **`selectedPage` 변경 경로의 동기 디스크 I/O·`WidgetCenter` 호출 회귀 금지**
   - `selectedPage.didSet`에서 `locationsStore.save`를 동기 호출하거나 위젯 리로드를 트리거하면 Release 기준 `sync_selectedPage_max_ms`가 `0.070 ms → 35+ ms`로 악화된다.
3. **`DomesticLocationCatalog.shortDisplayName(for:)`와 `searchableItems` 재결합 금지**
   - "중복 테이블 제거"를 명목으로 `shortNameByID`를 없애고 `searchableItems`로 통합하면, 메인 화면 최초 표시 시 `cold_shortDisplayName_ms`가 `30.974 ms → 5,164 ms`로 되돌아간다. `splitDistrict`·`numberedDongBase`를 다시 Swift Regex로 바꾸는 것도 금지한다.
4. **캐시 적중 시 `.loading` 상태 전환 및 현재 위치 5분 재사용 제거 금지**
   - "로딩 상태 일관화"를 이유로 이미 최신 캐시가 있는 지역에 `.loading(existing:)`을 강제하거나 `.currentLocation` 스와이프마다 `requestCurrentLocation()`을 호출하면 스와이프 도중 이중 SwiftUI 무효화와 불필요한 GPS/역지오코딩이 재발한다.
5. **`WeatherAtmosphereView`에 `.id(theme.kind)` 재부착 및 구름 `Shading` 프레임당 재생성 금지**
   - 테마 전환 시 2개의 `TimelineView`+`Canvas`가 0.65초간 동시 구동되어 GPU/CPU 부하가 배가된다.
6. **`WeatherDashboardView` 상시 `.mask { Rectangle() }`·이중 `GeometryReader`·원거리 페이지 무제한 마운트 회귀 금지**
   - `CompactHeaderMaskModifier` 조건부 적용과 `±2` 인접 페이지 윈도우(`isWithinActiveWindow`), 상세 시트 표시 중 배경 일시 정지 조건을 유지해야 한다.
7. **`TemperatureRangeBarView`의 `Canvas` → `GeometryReader` 회귀 금지**
   - 앱-위젯 공통화(`[P1-7]`) 시 **수식(`TemperatureRangeBarLayout`)만 공유**하고, 앱의 `TemperatureRangeBarView`는 반드시 `Canvas` 구현을 유지한다.

### 단계별 리팩터링 필수 검증 게이트

각 리팩터링 단계(특히 R1~R4) 완료 시 아래 기준을 모두 통과해야 한다.

| 검증 항목 | 실행 명령 / 기준 | 합격 기준 |
|---|---|---|
| **기능·회귀 테스트** | `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test` | 기존 55개 + 신규 추가 테스트 100% 통과 |
| **성능 회귀 게이트 (Release)** | `xcodebuild ... -configuration Release -only-testing:'YeongduWeatherTests/LocationsAndDashboardViewModelTests/measureDashboardSwipePerformanceMetrics()' test` | `sibling_observation_invalidations == 0`, `swipe_loading_churn_count == 0`, `swipe_widget_reloads == 0`, `swipe_location_requests == 0`, `cold_shortDisplayName_ms < 100 ms`, `sync_selectedPage_max_ms < 1.0 ms` |
| **앱·위젯 통합 빌드** | `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` | `BUILD SUCCEEDED` (Swift 6 동시성 경고 신규 증가 없음) |
| **실기기 Instruments 확인 (R2/R4 후 권장)** | Release/Profile 빌드 + `DashboardPerformance` `OSSignposter` | Animation Hitches / SwiftUI / Core Animation 히치 악화 없음 |

---

## 6. 실행 결과 요약 (2026-12-02 반영 완료)

> 작업 트리의 사용자 미커밋 로컬 서명 설정(`YeongduWeather.xcodeproj/project.pbxproj` 내 `DEVELOPMENT_TEAM` 등)을 Git에 유출하거나 훼손하지 않기 위해, 물리적 신규 `.swift` 파일 추가 없이 기존 타깃 연결 파일 내부의 명확한 타입·확장 경계로 책임 분리와 중복 제거를 완수했다.

| 단계 | 커밋 | 완료 내역 | 검증 결과 |
|---|---|---|---|
| **Phase R1** | `ac33b4f` | `AppGroupJSONFileIO` 도입(4개 App Group 저장소의 경로·원자 쓰기·`completeUntilFirstUserAuthentication` 통합), `WeatherSnapshotStore.prune()` `writeLock` 동기화 적용(`concurrentSaveAndPruneSafety` 테스트 추가), `WeatherBackgroundRefreshManager.handleAppRefreshTask` 및 `WeatherRefreshDiagnosticsStore.recordLoadResult` 통합(`backgroundTaskEntryPointKeychainPolicies` 테스트 추가) | `WeatherRepositoryAndCacheTests` + `WeatherWidgetTests` 통과 |
| **Phase R2** | `2292dff` | `WeatherDeepLink.requestedMetric(from:)` 및 `ForecastDetailTopic(deepLinkMetric:)` 분리, `WeatherAppViewModel`의 설정 변경 헬퍼·딥 링크 내비게이션·`refreshCurrentLocation`(5분 재사용·행정명 병합·폴백 복구) 분해, `KMASettingsModel`/`KMAWarningsState` DI 및 구버전 호환 `KMAJSONCoding` 적용, `WeatherPresentationFormatter`(`koreanWeekdayKST`, `fullDateKST`, `timestampKST`, `highLowSummaryText`) 단일화 | `LocationsAndDashboardViewModelTests` 통과 |
| **Phase R3** | `fc65a97` | `KMADynamicCodingKey` 공통 컨테이너 디코더 추출, `KMAValueDecoder.parseBoundedAmount`로 강수량·적설량 범위/정성 파서 통합, `KMAWeatherNormalizer`의 일별·시간별 병합 대형 함수 분해(`supplementTodayAllDayConditionIfNeeded`, `mergeBoundaryDailyForecast`, `resolveDailySectionAvailability`, `resolveShortTermDailyExtrema`, `mergeSlotWind`), `parseRetryAfterSeconds` 정적 락 보호 `DateFormatter` 전환 및 `WeatherGatewayClient` 역할 문서화 | `KMAResponseParsingTests`, `KMABaseTimeAndBoundaryTests`, `WeatherNormalizationAndMergeTests`, `GridAndCatalogTests` 통과 |
| **Phase R4** | `70dc341` | `ForecastDetailView`의 대표 측정값·포맷·빈 상태 문구·출처 수집 로직을 `ForecastDetailData` 계층으로 이동, `HomeWidgetContentContainer`로 홈 위젯 3종 폴백 분기 단일화, `TemperatureRangeBarGeometry`로 앱(`Canvas`)·위젯(`Capsule`) 범위 막대 기하 수식 공통화, `WeatherPageContentStack` 명명 정리 | Release 성능 게이트 통과, 전체 **57개 테스트 통과**, `generic/platform=iOS` Release 빌드 통과 |

### 남아 있는 선택적 개선 후보

1. **물리적 파일 분리 (`project.pbxproj` 정리 시점 이후 선택)**: 로컬 서명 설정 정리 이후 필요할 경우에만 `KMASettingsModel`/`KMAWarningsView` 및 `KMAUpstreamClient`/`KMAConnectionValidator`/`KMAValueDecoder`를 별도 파일로 이동 가능(현재는 동일 모듈 내 명확한 타입·`MARK` 경계로 이미 격리 완료).
2. **`WeatherMetricsGridView` 타일 요약 모델화 (`P2-4`)**: 향후 ASOS(기압·시정·이슬점), 자외선, 일출·일몰 등 신규 기상청/공공데이터 지표를 실제 연결하는 시점에 타일 요약 구조체를 함께 도입하는 것이 가장 자연스럽다.
