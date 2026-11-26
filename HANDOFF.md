# YeongduWeather 인수인계

## 현재 단계

2026-11-26 (KST) · **3단계 SwiftUI 날씨 사용자 인터페이스 및 지역 관리 구현 완료**.
Xcode 27.2 / iOS SDK 27.2, Swift 6 언어 모드, 최소 배포 iOS 17.0.
2단계에서 완성한 기상청 데이터 모델·정규화 엔진·`WeatherRepository`를 무수정으로 재사용하여 Apple 기본 날씨 앱의 정보 계층을 참고한 메인 대시보드, 시간별 가로 스크롤, 최대 10일 일별 예보·기온 범위 막대 그래프(오늘 현재 기온 점 표시), 상세 날씨 그리드, Core Location 일회성 권한·위치 어댑터, 국내 지역 검색·즐겨찾기 관리 및 다중 페이지 전환 UI를 구현했다. 픽셀 단위 시각 미세 조정과 입자·구름 모션 애니메이션은 Phase 6 범위로 남겨두었다.

## 주요 설계 결정

- **기존 데이터 계층 무수정 재사용** — `Shared`, `Gateway`, `YeongduWeather/Data`의 코드를 변경하지 않고 `@MainActor @Observable` 기반 `WeatherAppViewModel`에서 `WeatherRepository`와 `SavedLocationsStore`, `CoreLocationWeatherProvider`를 조율한다.
- **최초 진입 무권한 원칙 및 개인정보 보호** — 최초 실행 시 위치 권한 팝업을 자동으로 띄우지 않고 기본 저장 지역(`서울특별시`)을 먼저 표시한다. 사용자가 하단 내비게이션 또는 지역 목록에서 '나의 위치'를 명시적으로 탭할 때만 `WhenInUse` 일회성 위치를 요청하며, 대략적 위치(`reducedAccuracy`)·권한 거부·대한민국 영역 밖 좌표를 구분 안내한다. 원시 GPS 좌표 이력은 저장·전송하지 않고 격자·표시 이름 스냅샷만 보관한다.
- **디자인 시스템과 Liquid Glass 적용 경계** — `WeatherSceneTheme`이 날씨 상태와 KST 낮·밤 시간대(`06:00..<18:30`)에 맞춰 대기 그라디언트와 기온 범위 막대 색상을 결정한다. 본문 카드는 `.ultraThinMaterial`(투명도 줄이기·대비 증가 자동 대응)을 사용하고, 하단 내비게이션 컨트롤·페이지 표시기 캡슐에만 `#available(iOS 26.0, *)` 분기로 Liquid Glass(`.glassEffect`, `.buttonStyle(.glass)`)를 적용했다.
- **정직한 데이터 표기 및 접근성** — 결측값을 `0°`나 `맑음`으로 대체하지 않으며(`--`, `데이터 없음`, `상태 정보 없음`), 실황에 없는 하늘 상태를 예보로 보완한 경우 출처 안내를 표시한다. 체감온도는 공식 제공값과 기상청 산출식 계산값·산출 기준 외 상태를 구분하고, 기상청 예보 API가 제공하지 않는 일출·일몰은 임의 시각 생성 없이 `데이터 없음(천문 자료 미연동)` 상태로 표시한다. 접근성 큰 글자(`DynamicTypeSize.isAccessibilitySize`)에서는 일별 행을 세로 스택으로 전환하고 상세 그리드를 1열로 접는다.

## 구현된 화면과 UI·데이터 핵심 코드 위치

| 구분 | 위치 | 역할 |
| --- | --- | --- |
| 앱 진입점 | [YeongduWeatherApp.swift](YeongduWeather/App/YeongduWeatherApp.swift) | `WeatherAppViewModel` 초기화, `WeatherDashboardView` 연결 및 포그라운드 복귀 갱신. |
| 메인 화면·페이지 전환 | [WeatherDashboardView.swift](YeongduWeather/Features/Dashboard/WeatherDashboardView.swift), [WeatherAppViewModel.swift](YeongduWeather/Features/Dashboard/WeatherAppViewModel.swift) | 다중 지역 좌우 `TabView` 페이지 전환, 당겨서 새로고침, 오류·권한 배너, 하단 Liquid Glass 컨트롤·페이지 점 표시기. |
| 상단 요약 헤더 | [WeatherHeroHeaderView.swift](YeongduWeather/Features/Dashboard/WeatherHeroHeaderView.swift) | 지역명, 나의 위치/대략적 위치 표시, 현재 기온, 날씨 상태(예보 보완 안내), 최고·최저, 체감온도, 신선도·저장 자료·Mock 배지. |
| 시간별·일별 예보 | [HourlyForecastStripView.swift](YeongduWeather/Features/Dashboard/HourlyForecastStripView.swift), [DailyForecastCardView.swift](YeongduWeather/Features/Dashboard/DailyForecastCardView.swift) | 시간별 가로 스크롤, 최대 10일 일별 목록(오전·오후 분리 아이콘, 중기 광역 안내), `TemperatureRangeBarView`(기온 범위 막대 + 오늘 현재 기온 위치 점). |
| 상세 날씨 그리드 | [WeatherMetricsGridView.swift](YeongduWeather/Features/Dashboard/WeatherMetricsGridView.swift) | 강수확률, 강수량, 바람(16방위·풍속·동서/남북 성분·방향 화살표), 습도, 체감온도, 일출·일몰(미연동 안내), 조건부 신적설·낙뢰·유의파고·중기전망 카드 및 기상청 출처 푸터. |
| 지역 검색·즐겨찾기 관리 | [LocationsManagementView.swift](YeongduWeather/Features/Locations/LocationsManagementView.swift), [WeatherPreviewFixtures.swift](YeongduWeather/Features/PreviewSupport/WeatherPreviewFixtures.swift) | 국내 시·군·구 검색(`.searchable`), 검색 결과 날씨 미리보기 및 추가 시트, 즐겨찾기 스와이프 삭제·드래그 재정렬, `#Preview` 픽스처. |
| 위치·저장 지역 계층 | [CoreLocationWeatherProvider.swift](YeongduWeather/Location/CoreLocationWeatherProvider.swift), [DomesticLocationCatalog.swift](YeongduWeather/Location/DomesticLocationCatalog.swift), [SavedLocationsStore.swift](YeongduWeather/Location/SavedLocationsStore.swift) | Core Location 일회성 위치·역지오코딩 어댑터, 전국 시·군·구 검색 카탈로그, 즐겨찾기 순서 및 마지막 선택 페이지 복원 저장소. |
| 디자인 시스템 | [WeatherTheme.swift](YeongduWeather/DesignSystem/WeatherTheme.swift), [WeatherPresentationFormatter.swift](YeongduWeather/DesignSystem/WeatherPresentationFormatter.swift), [WeatherCardAndBackdrop.swift](YeongduWeather/DesignSystem/WeatherCardAndBackdrop.swift) | 날씨·시간대별 배경 테마, SF Symbols 매퍼, 단위·VoiceOver 문자열 포맷터, 반투명 카드 컨테이너, `WeatherBackdrop`. |
| 공통 데이터·게이트웨이 | [Shared](Shared), [Gateway](Gateway), [YeongduWeather/Data](YeongduWeather/Data) | 2단계에서 구현한 격자 변환, KST 회차 계산, JSON/XML 파서, 단기·중기 정규화, 원자적 캐시 및 `WeatherRepository`. |
| 테스트 | [YeongduWeatherTests](YeongduWeatherTests) | 데이터 계층 5개 스위트 + 위치·검색·즐겨찾기·복원·포맷터 검증 [LocationsAndDashboardViewModelTests.swift](YeongduWeatherTests/LocationsAndDashboardViewModelTests.swift) (총 6개 스위트 26개 테스트). |

## 빌드 및 테스트 명령과 검증 결과

```sh
plutil -lint YeongduWeather.xcodeproj/project.pbxproj YeongduWeatherWidget/Info.plist
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath /tmp/yeongduweather-phase3-test-dd CODE_SIGNING_ALLOWED=NO test
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' -derivedDataPath /tmp/yeongduweather-phase3-device-dd CODE_SIGNING_ALLOWED=NO build
xcrun simctl install "iPhone 18 Pro" /tmp/yeongduweather-phase3-test-dd/Build/Products/Debug-iphonesimulator/YeongduWeather.app
xcrun simctl launch "iPhone 18 Pro" xyz.yeongdu.yeongduweather
```

- **자동 테스트 통과** — iPhone 18 Pro 시뮬레이터(iOS 27.0)에서 6개 스위트 **26개 테스트 전부 통과**(최초 진입 무권한 보장, 사용자 요청 시 권한·대략적 위치 반영, 권한 거부 시 수동 지역 검색·추가·재정렬·삭제, 재실행 시 마지막 선택 페이지 복원, 포맷터·낮/밤 테마 검증 포함).
- **빌드 및 시뮬레이터 실행 확인** — SwiftUI `#Preview` 포함 Debug 시뮬레이터 빌드 및 서명 없는 Release 기기용 빌드(`YeongduWeather.app` + `YeongduWeatherWidget.appex`) 경고 없이 성공. iPhone 18 Pro 시뮬레이터에 설치·실행하여 위치 권한 팝업 없이 대시보드(요약 헤더, 시간별 가로 스크롤, 일별 기온 막대, 하단 컨트롤 바)가 정상 렌더링되는 것을 확인했다.
- **미검증 사항** — 기상청 실제 서비스 키 및 외부 게이트웨이 서버 미제공으로 실제 OpenAPI 응답 연동은 미검증(`isMockData = true` 픽스처 구동). 실기기 GPS 이동·서명·프로비저닝·실제 홈 화면 위젯 동작 및 VoiceOver 실기기 탐색은 미검증 상태다.

## 미해결 문제와 다음 단계 작업 범위

1. **WidgetKit 실데이터 타임라인 및 App Intents 지역 선택 연결** — `YeongduWeatherWidget`의 자리표시자 공급자를 공유 `WeatherSnapshotStore(.readOnly)` / `WeatherRepository` 기반 타임라인과 저장 지역 선택 `WidgetConfigurationIntent`, 위젯 딥 링크로 확장한다.
2. **예보 상세·특보·천문 데이터 확장** — 기상특보 어댑터(`WeatherAlertBanner`), 한국천문연구원 일출·일몰 연동, 실제 `KMA_SERVICE_KEY` 주입 시 계약 검증을 수행한다.
3. **Phase 6 시각 완성도 및 모션 고도화** — 날씨 상태별 `TimelineView(.animation)` / `Canvas` 구름·강수 입자 모션과 세밀한 레이아웃·타이포그래피 다듬기를 진행한다.
