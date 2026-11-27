# YeongduWeather 인수인계

## 현재 단계

2026-11-27 (KST) · **4단계 WidgetKit 홈·잠금 화면 날씨 위젯 및 App Intents 연동 완료**.
Xcode 27.2 / iOS SDK 27.2, Swift 6 언어 모드, 최소 배포 iOS 17.0.
기존 데이터 계층(`Shared`, `Gateway`, `YeongduWeather/Data`)과 디자인 포맷터(`WeatherTheme`, `WeatherPresentationFormatter`), 지역 카탈로그(`DomesticLocationCatalog`, `SavedLocationsStore`)를 앱과 위젯 확장에 공통 연결하여 코드 중복 없이 홈 화면(Small·Medium·Large) 및 잠금 화면(Inline·Circular·Rectangular) 6종 구성형 위젯, App Groups 공유 읽기, 다중 시간대 타임라인 투영, `WidgetCenter` 리로드 알림 및 지역 검증형 딥 링크 이동을 완성했다. 픽셀 단위 시각 미세 조정은 Phase 6 범위로 남겨두었다.

## 주요 설계 결정 및 WidgetKit 정책 반영

- **App Intents 지역 설정 및 검색** — `SelectWeatherLocationIntent`와 `WidgetLocationOptionEntity` / `WidgetLocationEntityQuery`(`EntityStringQuery`)를 앱·위젯 양쪽 타깃에 공유 등록했다. 기본값은 `'나의 위치'`이며, 저장된 즐겨찾기 목록을 우선 노출하고 위젯 편집 화면 내에서 전국 시·군·구 문자열 검색을 지원한다.
- **App Groups 읽기·쓰기 분리 및 자체 네트워크 정책** — 두 타깃에 동일한 App Group(`group.xyz.yeongdu.yeongduweather`) 엔타이틀먼트를 구성했다. 앱은 원자적 쓰기(`.readWrite`) 후 `SystemWidgetReloadNotifier`로 디바운스된 `WidgetCenter.shared.reloadTimelines(ofKind: "YeongduWeather")`를 호출하고, 위젯은 읽기 전용(`.readOnly`)으로 공유 캐시를 최우선 소비한다. 앱 미실행으로 캐시가 비어 있거나 만료된 경우에만 보수적 주기(최소 30분~최대 60분)와 8초 제한 시간으로 게이트웨이를 조회해 API 호출량을 보호한다.
- **WidgetKit 갱신·위치·애니메이션 제약 준수** — iOS는 정시 리로드를 보장하지 않고 일일 타임라인 예산을 조정하므로, 한 번의 스냅샷에서 현재 시각과 향후 5개 정시(`+1h…+5h`) 엔트리를 미리 투영해 `.after(30~60분)` 재조회 지연 시에도 매 정시 시간별 예보가 자동 전환되게 했다. 위치는 `NSWidgetWantsLocation` 및 `CLLocationManager.isAuthorizedForWidgetUpdates` 허용 범위의 최근 유효 고정값과 앱이 저장한 `lastKnownCurrentLocation` 중 최신값을 사용하며(권한 팝업·상시 추적 불가 시 안내 상태 표출), 연속 애니메이션 대신 정적 대기 배경과 `.contentTransition(.numericText())`만 사용한다.
- **오프라인·오래된 자료 처리 및 딥 링크 검증** — 오프라인·호출량 제한 시 마지막 정상 스냅샷을 유지하고 `저장됨` 표시를 붙인다. 실황 관측 후 6시간이 지난 경우에는 낡은 관측 기온을 숨기고 해당 시각의 유효 예보 기온으로 전환(`isForecastDerivedTemperature = true`)한다. 모든 위젯은 `.widgetURL`로 `yeongduweather://weather?...`를 연결하며, 앱의 `WeatherAppViewModel.handleDeepLink`가 `DomesticLocationCatalog` 대조 후 검증된 지역으로만 이동한다.
- **렌더링 모드 및 패밀리별 밀도** — 홈 위젯은 `.fullColor`에서 날씨·낮/밤 그라디언트 배경을, `.accented`/`.vibrant`(틴트 홈 화면·스탠바이)에서 투명 배경과 `.widgetAccentable()` 계층을 적용한다. 잠금 화면은 시스템 스타일(`Gauge(.accessoryCircular)`, `AccessoryWidgetBackground`, `ViewThatFits`)을 사용한다.

## 변경·추가된 파일과 핵심 코드 위치

| 구분 | 위치 | 역할 |
| --- | --- | --- |
| App Intents·딥 링크 | [WeatherWidgetConfigurationIntent.swift](Shared/Intents/WeatherWidgetConfigurationIntent.swift), [WeatherDeepLink.swift](Shared/DeepLink/WeatherDeepLink.swift) | 위젯 위치 선택 Intent·검색형 `AppEntity`, `yeongduweather://` URL 생성·검증. |
| 위젯 타임라인·리로드 | [WeatherWidgetEntry.swift](Shared/WidgetSupport/WeatherWidgetEntry.swift), [WeatherWidgetTimelineAssembler.swift](Shared/WidgetSupport/WeatherWidgetTimelineAssembler.swift), [WidgetReloadNotifying.swift](Shared/WidgetSupport/WidgetReloadNotifying.swift), [WeatherWidgetTimelineProvider.swift](YeongduWeatherWidget/WeatherWidgetTimelineProvider.swift) | 시간대별 투영 모델, 공유 캐시·제한 시간 네트워크·오프라인 폴백 조립기, `WidgetCenter` 디바운스 리로드, `AppIntentTimelineProvider`. |
| 홈·잠금 화면 위젯 뷰 | [YeongduWeatherWidget.swift](YeongduWeatherWidget/YeongduWeatherWidget.swift), [HomeScreenWeatherWidgetViews.swift](YeongduWeatherWidget/Views/HomeScreenWeatherWidgetViews.swift), [LockScreenWeatherWidgetViews.swift](YeongduWeatherWidget/Views/LockScreenWeatherWidgetViews.swift) | Small·Medium·Large 및 Inline·Circular·Rectangular 6종 위젯 레이아웃, 렌더링 모드 대응 배경·심볼, 6종 전체 `#Preview`. |
| 앱 연동·엔타이틀먼트 | [YeongduWeatherApp.swift](YeongduWeather/App/YeongduWeatherApp.swift), [WeatherAppViewModel.swift](YeongduWeather/Features/Dashboard/WeatherAppViewModel.swift), [SavedLocationsStore.swift](YeongduWeather/Location/SavedLocationsStore.swift), [YeongduWeather.entitlements](YeongduWeather/YeongduWeather.entitlements), [YeongduWeatherWidget.entitlements](YeongduWeatherWidget/YeongduWeatherWidget.entitlements), [YeongduWeather/Info.plist](YeongduWeather/Info.plist), [YeongduWeatherWidget/Info.plist](YeongduWeatherWidget/Info.plist) | `.onOpenURL` 딥 링크 이동, 갱신·즐겨찾기 변경 시 위젯 리로드 요청, 읽기 전용 스토어 모드, App Groups 및 `NSWidgetWantsLocation` 설정. |
| 테스트 | [WeatherWidgetTests.swift](YeongduWeatherTests/WeatherWidgetTests.swift) | 딥 링크, `EntityStringQuery` 검색, 공유 캐시 무네트워크 적중·6개 정시 투영, 오프라인 폴백·6시간 경과 전환, 위젯 위치 권한 분기, 리로드·카탈로그 대조 검증(총 7개 스위트 32개 테스트). |

## 빌드 및 테스트 명령과 검증 결과

```sh
plutil -lint YeongduWeather.xcodeproj/project.pbxproj YeongduWeather/Info.plist YeongduWeatherWidget/Info.plist YeongduWeather/YeongduWeather.entitlements YeongduWeatherWidget/YeongduWeatherWidget.entitlements
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath /tmp/yeongduweather-phase4-test-dd CODE_SIGNING_ALLOWED=NO test
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' -derivedDataPath /tmp/yeongduweather-phase4-device-dd CODE_SIGNING_ALLOWED=NO build
```

- **자동 테스트 통과** — iPhone 18 Pro 시뮬레이터(iOS 27.0)에서 7개 스위트 **32개 테스트 전부 통과**.
- **확장·프리뷰·통합 빌드 통과** — 6종 위젯 `#Preview` 및 `AppIntents` 메타데이터 추출을 포함한 Debug 시뮬레이터 빌드와 서명 없는 Release 기기용 빌드(`YeongduWeather.app` + `YeongduWeatherWidget.appex`, `APPLICATION_EXTENSION_API_ONLY = YES`) 모두 컴파일 경고 없이 성공. 시뮬레이터 설치 및 `yeongduweather://` URL 스킴 등록 확인 완료.

## 실기기에서 별도로 확인해야 하는 사항 (미검증 구분)

1. **서명 및 App Groups 공유 컨테이너** — Apple 개발자 계정 팀 설정 및 `group.xyz.yeongdu.yeongduweather` 프로비저닝 등록 후, 앱에서 갱신·편집한 스냅샷과 즐겨찾기 목록이 실기기 위젯 확장에서 즉시 읽히는지 확인.
2. **홈 화면·잠금 화면·스탠바이 실표출** — 홈 화면(Small·Medium·Large, 라이트/다크/아이콘 틴트 모드) 및 잠금 화면(Inline·Circular·Rectangular) 갤러리 추가, '위젯 편집'을 통한 지역 검색·전환 동작 확인.
3. **위젯 위치 권한(`authorizedForWidgetUpdates`)** — 실기기에서 '나의 위치' 위젯 사용 시 위치 권한 허용 전후 표시 전환, 대략적 위치 및 지역 이동 후 반영 여부 확인.
4. **위젯 탭 딥 링크 및 다중 위젯 운영** — 서로 다른 지역으로 설정한 여러 위젯을 각각 탭했을 때 해당 지역 대시보드로 정확히 전환되는지 확인.
5. **장기 타임라인 예산 및 오프라인 복구** — 여러 날에 걸친 iOS 시스템 타임라인 갱신 간격, 저전력·비행기 모드 진입 시 저장 자료 표기 및 6시간 경과 실황 전환 확인.
6. **실제 기상청 API 연동** — 운영 게이트웨이에 `KMA_SERVICE_KEY` 주입 시 실데이터 응답 및 일일 호출량 추이 확인(현재 기본값은 무인증 Mock 픽스처 모드).

## 다음 단계 작업 범위

1. **추가 기상 데이터·상세 화면 확장(필요 시)** — 기상특보 어댑터(`WeatherAlertBanner`), 한국천문연구원 일출·일몰 데이터 연동, 운영 게이트웨이 실측 검증.
2. **Phase 6 시각 완성도 및 날씨 모션 고도화** — 앱 대시보드의 날씨 상태별 `TimelineView(.animation)` / `Canvas` 모션과 앱·위젯 전반의 세밀한 타이포그래피·여백·시각적 완성도 개선.
