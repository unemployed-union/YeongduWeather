# YeongduWeather 인수인계

## 현재 단계

2026-11-27 (KST) · **5단계 기능·안정성 점검 및 설정·단위·백그라운드 보완 완료**.
Xcode 27.2 / iOS SDK 27.2, Swift 6 언어 모드, 최소 배포 iOS 17.0.
기존 데이터·UI·위젯 구조를 재작성하지 않고 실제 누락·개선 포인트를 보완했다: 온도(`°C`/`°F`)·풍속(`m/s`/`km/h`/`mph`/`kt`) 단위 변환 및 App Group 공유 저장소(`WeatherPreferencesStore`), 설정 화면(`WeatherSettingsView`), `BGAppRefreshTask` 백그라운드 갱신(`WeatherBackgroundRefreshManager`), 포그라운드 복귀 시 위치 권한 변경(`authorized ↔ denied/restricted`) 자동 대응, 오프라인 역지오코딩 2.5초 타임아웃 안전장치, 동일 격자 즐겨찾기 초기 로드 중복 제거 및 단위 테스트 34건 검증.

## Phase 6 (Codex 디자인·애니메이션 개선) 인계 맵

### 현재 화면별 구현 파일
- **앱 진입·생명주기·백그라운드**: [YeongduWeatherApp.swift](YeongduWeather/App/YeongduWeatherApp.swift)
- **메인 대시보드·페이지 전환·오류/권한 카드**: [WeatherDashboardView.swift](YeongduWeather/Features/Dashboard/WeatherDashboardView.swift), [WeatherAppViewModel.swift](YeongduWeather/Features/Dashboard/WeatherAppViewModel.swift)
- **지역 검색·즐겨찾기·검색 미리보기 시트**: [LocationsManagementView.swift](YeongduWeather/Features/Locations/LocationsManagementView.swift)
- **설정 화면(단위·위치·캐시 초기화)**: [WeatherSettingsView.swift](YeongduWeather/Features/Settings/WeatherSettingsView.swift)
- **프리뷰 픽스처**: [WeatherPreviewFixtures.swift](YeongduWeather/Features/PreviewSupport/WeatherPreviewFixtures.swift)

### 공통 UI 컴포넌트
- **상단 요약 헤더**: [WeatherHeroHeaderView.swift](YeongduWeather/Features/Dashboard/WeatherHeroHeaderView.swift)
- **시간별 예보 가로 스크롤**: [HourlyForecastStripView.swift](YeongduWeather/Features/Dashboard/HourlyForecastStripView.swift)
- **일별 예보(10일) 및 기온 범위 막대**: [DailyForecastCardView.swift](YeongduWeather/Features/Dashboard/DailyForecastCardView.swift) (`TemperatureRangeBarView`)
- **상세 날씨 지표 그리드·중기전망·출처 푸터**: [WeatherMetricsGridView.swift](YeongduWeather/Features/Dashboard/WeatherMetricsGridView.swift) (`MetricTileView`, `WeatherAttributionFooterView`)
- **반투명 카드 컨테이너·Liquid Glass 보조**: [WeatherCardAndBackdrop.swift](YeongduWeather/DesignSystem/WeatherCardAndBackdrop.swift) (`WeatherCardContainer`, `adaptiveNavigationGlassCapsule`, `adaptiveGlassControlButtonStyle`)
- **아이콘·단위·한국어/VoiceOver 포맷터**: [WeatherPresentationFormatter.swift](YeongduWeather/DesignSystem/WeatherPresentationFormatter.swift) (`WeatherConditionIconView`)

### 디자인 토큰 및 색상 관리 위치
- **레이아웃·여백·모서리·폭 토큰**: [WeatherTheme.swift](YeongduWeather/DesignSystem/WeatherTheme.swift) (`WeatherLayoutTokens`: `horizontalMargin=20`, `cardSpacing=14`, `cardCornerRadius=18`, `cardPadding=16`, `maxReadableColumnWidth=680`)
- **장면 팔레트·기온 범위 막대 색상**: [WeatherTheme.swift](YeongduWeather/DesignSystem/WeatherTheme.swift) (`WeatherSceneTheme`, `WeatherSceneKind`, `temperatureBarColors`)
- **단위 설정 모델·환경 키**: [WeatherPreferences.swift](Shared/Models/WeatherPreferences.swift) (`TemperatureUnit`, `WindSpeedUnit`, `WeatherPreferencesStore`, `EnvironmentValues.weatherPreferences`)

### 날씨 배경 구현 위치
- **앱 대시보드 배경**: [WeatherCardAndBackdrop.swift](YeongduWeather/DesignSystem/WeatherCardAndBackdrop.swift)의 `WeatherBackdrop` (현재 Phase 6 전 정적 그라디언트 + 상단 광원/구름 블러 레이어 상태. `TimelineView(.animation)` 및 `Canvas` 강수·구름 입자 모션, 동작 줄이기/저전력 모드 대응은 Phase 6 구현 대상)
- **홈 화면 위젯 배경**: [HomeScreenWeatherWidgetViews.swift](YeongduWeatherWidget/Views/HomeScreenWeatherWidgetViews.swift)의 `WidgetAtmosphericBackground` (`.fullColor` 그라디언트 / 틴트 모드 `Color.clear`)

### 위젯별 구현 파일
- **위젯 진입점·구성·6종 Preview**: [YeongduWeatherWidget.swift](YeongduWeatherWidget/YeongduWeatherWidget.swift) (`YeongduWeatherWidgetEntryView`)
- **홈 화면 Small / Medium / Large**: [HomeScreenWeatherWidgetViews.swift](YeongduWeatherWidget/Views/HomeScreenWeatherWidgetViews.swift) (`SmallWeatherWidgetView`, `MediumWeatherWidgetView`, `LargeWeatherWidgetView`, `WidgetCompactTemperatureBar`)
- **잠금 화면 Inline / Circular / Rectangular**: [LockScreenWeatherWidgetViews.swift](YeongduWeatherWidget/Views/LockScreenWeatherWidgetViews.swift) (`InlineAccessoryWeatherView`, `CircularAccessoryWeatherView`, `RectangularAccessoryWeatherView`)
- **타임라인·App Intents·딥 링크**: [WeatherWidgetTimelineProvider.swift](YeongduWeatherWidget/WeatherWidgetTimelineProvider.swift), [WeatherWidgetTimelineAssembler.swift](Shared/WidgetSupport/WeatherWidgetTimelineAssembler.swift), [WeatherWidgetEntry.swift](Shared/WidgetSupport/WeatherWidgetEntry.swift), [WeatherWidgetConfigurationIntent.swift](Shared/Intents/WeatherWidgetConfigurationIntent.swift), [WeatherDeepLink.swift](Shared/DeepLink/WeatherDeepLink.swift), [WidgetReloadNotifying.swift](Shared/WidgetSupport/WidgetReloadNotifying.swift)

### 알려진 시각적 문제
- 앱과 위젯 배경이 정적 그라디언트와 단일 광원 원형만 배치된 초기 상태이며, 날씨 상태별(`비`, `눈`, `구름많음`, `흐림`, `뇌우`, `맑음 낮/밤`) 구분되는 입자·구름 모션이 아직 없다.
- 스크롤 시 상단 `WeatherHeroHeaderView`가 Apple 날씨처럼 부드럽게 축소·고정(sticky compact header)되지 않고 일반 스크롤로 위로 밀려난다.
- `HourlyForecastStripView`와 `DailyForecastCardView` 헤더 탭 시 확장 상세 화면(`ForecastDetail`) 연결은 후속 시각·화면 고도화 여지가 남아 있다.
- 위젯 `LargeWeatherWidgetView`의 5일 행과 `CircularAccessoryWeatherView`의 게이지 여백/폰트 크기는 실기기 홈·잠금 화면에서의 픽셀 단위 다듬기가 필요하다.

### 빌드·테스트 및 실기기 검증 결과
- **자동 테스트(시뮬레이터)**: `xcodebuild test` (iPhone 18 Pro, iOS 27.0) 7개 스위트 **34개 테스트 전부 통과** (격자 변환, KMA JSON/XML 파싱·결측, 회차·자정 경계, 병합·체감온도, 캐시·429·오프라인, 위치 권한·단위 변환·설정 저장·백그라운드 갱신·위젯 타임라인·딥 링크 포함).
- **통합 빌드**: Debug 시뮬레이터 및 서명 없는 Release 기기용 빌드(`YeongduWeather.app` + `YeongduWeatherWidget.appex`) 경고 없이 성공.
- **실기기 검증 결과**: **미검증** (Apple 개발자 팀 서명 및 실기기 미연결 상태). 실기기에서 서명된 App Groups 컨테이너 공유, 홈·잠금 화면 위젯 실표출·틴트 모드, `BGAppRefreshTask` 실제 OS 스케줄링, 실기기 GPS 이동 및 VoiceOver 탐색 확인이 필요하다.

### 미해결 기능적 문제
- **기상청 실데이터 연동 미검증**: `KMA_SERVICE_KEY` 및 운영 HTTPS 게이트웨이 URL(`YEONGDU_WEATHER_GATEWAY_URL`)이 제공되지 않아 기본 Mock 픽스처(`isMockData = true`)로 동작 중이다.
- **일출·일몰 및 기상특보 미연동**: 기상청 동네·중기예보 API에 일출·일몰 및 특보가 없어 해당 카드는 `데이터 없음(천문 자료 미연동)`으로 표시하며 특보 배너(`WeatherAlertBanner`)는 추후 연동 대상이다.
- **검색 카탈로그 범위**: [DomesticLocationCatalog.swift](YeongduWeather/Location/DomesticLocationCatalog.swift)는 주요 시·도 및 시·군·구 80여 생활권을 내장하며, 전국 모든 읍·면·동 단위가 필요할 경우 정적 카탈로그 또는 지오코딩 연동 확장이 필요하다.
