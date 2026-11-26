# YeongduWeather 인수인계

## 현재 단계

2026-11-26 (KST) · **2단계 기상청 날씨 데이터 계층 구현 완료**.
Xcode 27.2 / iOS SDK 27.2, Swift 6 언어 모드, 최소 배포 iOS 17.0.
Phase 1에서 확정한 디렉터리·게이트웨이 인증·공유 저장 구조를 유지한 채 앱(`YeongduWeather`)과 위젯(`YeongduWeatherWidget`)이 공통 사용하는 도메인 모델, 기상청 파서·정규화 엔진, 캐시·네트워크 서비스 계층과 Swift Testing 단위 테스트(`YeongduWeatherTests`)를 완성했다. 전체 UI 및 날씨 애니메이션은 이번 단계 범위에서 제외해 기존 시작 화면을 유지했다.

## 주요 설계 결정

- **인증 및 Mock 분리** — 클라이언트는 공개 HTTPS 게이트웨이(`GET /v1/weather?nx=…&ny=…`)만 호출하며 기상청 인증키를 번들·설정에 포함하지 않는다. 서버/로컬 게이트웨이 엔진만 런타임 환경변수(`KMA_SERVICE_KEY`)를 읽고 단일 URL 인코딩(`KMAKeyPercentEncoder`)과 로그 민감정보 제거(`SensitiveDataRedactor`)를 수행한다. API 키 미제공 환경에서는 `KMAMockUpstreamTransport`가 동일한 파서·정규화 파이프라인을 구동하며 `DataProvenance.isMockData = true`(`snapshot.containsMockData == true`)로 실제 API 응답과 엄격히 구분한다.
- **시간·격자·지역 매핑** — `KMACalendar`가 기기 설정과 무관하게 그레고리안 `Asia/Seoul` 기준으로 발표·유효 시각과 KST 자정 경계를 계산하고 전송·저장은 UTC ISO 8601을 사용한다. `KMAGridConverter`는 공식 DFS LCC 투영(정·역변환 및 범위 검증)을 수행하며, `MidTermRegionCatalog`(기준일 `2026-11-26`)는 등록된 국내 행정구역만 광역 육상(`landRegId`)·도시 기온(`temperatureRegId`)·전망(`outlookStationId`) 코드로 매핑하고 미등록 해상·국외 셀은 인접 도시로 치환하지 않는다.
- **회차 선택·파싱·병합** — `KMABaseTimeCalculator`가 실황(`HH:10`), 초단기예보(`HH:45`), 단기예보(8회 발표 + 10분), 중기예보(`06:10`/`18:10`) 조회 가능 회차를 계산하고 `NO_DATA`(`03`) 시에만 직전 회차로 1회 되감는다(인증·할당량 오류는 되감기 금지). `KMAResponseParser`는 빈 `items: ""` 응답, 게이트웨이 XML 오류, 페이지 누락·격자 불일치, `±900` 결측 센티널(영하 기온·음수 바람 성분 보존), 강수·적설·풍속의 무강수/수치/미만/구간/이상/정성 코드를 구분한다.
- **정규화 및 체감온도** — 실황에 없는 하늘 상태는 해당 시각의 유효 예보에서 보완하되 `skyProvenance`로 출처를 분리한다. 시간별 슬롯은 초단기 유효 구간에서 초단기 우선 + 동일 `validAt` 단기로 결측 필드(`POP`, `SNO` 등)만 보완한다. 일별 예보는 단기 공식 `TMN`/`TMX` 우선 후 중기 육상(오전·오후 분리 보존)·기온을 KST 날짜별로 병합하며 공간 해상도(`.grid5km`, `.regionalMidTerm`, `.mergedGridAndRegional`)를 표시한다. 체감온도는 여름철(5~9월, Stull 습구온도 + 2022 기상청 식)과 겨울철(10~4월, JAG/TI `Ta <= 10°C & V >= 1.3 m/s`) 공식 산출식을 적용하고 `.calculated`와 `.officialProvided`, `.outsideFormulaDomain`을 타입으로 구분한다.
- **캐시·중복 방지·신선도** — `WeatherRepository`(`actor`)가 메모리 → 원자적 공유 디스크(`WeatherSnapshotStore`, 앱 `readWrite` / 위젯 `readOnly`, 단조성 역전 방지 및 당일 `TMN`/`TMX` 보존) → 조건부 요청(`ETag`/`304`) 순으로 조회하고 동일 격자 동시 요청을 하나로 합친다. 일시 장애는 지수 백오프+지터로 제한 재시도하며, `429`/`Retry-After` 및 오프라인 시 마지막 정상 스냅샷을 유지한다. 실황은 90분 초과 시 `.stale`, 6시간 초과 시 `.expiredHidden`(`visibleCurrentConditions == nil`) 처리하고 지난 시간별 슬롯을 제외한다.

## 변경된 파일과 핵심 코드 위치

| 위치 | 내용 |
| --- | --- |
| [GridCoordinate.swift](Shared/Location/GridCoordinate.swift), [MidTermRegionCatalog.swift](Shared/Location/MidTermRegionCatalog.swift) | WGS84 ↔ KMA DFS 격자 정·역변환, `LocationID`/`WeatherLocation`, 국내 중기예보 구역 코드 카탈로그. |
| [KMACalendar.swift](Shared/Time/KMACalendar.swift) | `Asia/Seoul` 그레고리안 달력·자정 경계·`"2400"` 정규화, 테스트용 `WeatherClock`, UTC ISO 8601 코더. |
| [WeatherValues.swift](Shared/Models/WeatherValues.swift), [WeatherSnapshot.swift](Shared/Models/WeatherSnapshot.swift) | 실황·시간별·일별·중기전망·버전 모델, 강수·적설·풍속 범주, 출처(`DataProvenance`), 기상청 체감온도 계산기, 신선도 정책(`WeatherFreshnessPolicy`). |
| [WeatherSnapshotStore.swift](Shared/Storage/WeatherSnapshotStore.swift) | App Group/캐시 경로의 원자적 JSON 저장소, 스키마 검증, 섹션 단조성 보호, 위젯 읽기 전용 모드. |
| [KMABaseTimeCalculator.swift](Gateway/Schedule/KMABaseTimeCalculator.swift), [KMAAuthAndRedaction.swift](Gateway/Security/KMAAuthAndRedaction.swift) | API별 발표·배포 지연 슬롯 계산, 환경변수 키 공급, 단일 퍼센트 인코딩, URL·로그 민감정보 마스킹. |
| [KMAResponseParser.swift](Gateway/Parsing/KMAResponseParser.swift), [KMAWeatherNormalizer.swift](Gateway/Normalization/KMAWeatherNormalizer.swift) | 초단기실황·초단기예보·단기예보·버전·중기육상·중기기온·중기전망 JSON/XML 파서, 결측·단위 정규화, 다중 API 병합기. |
| [KMAWeatherGatewayEngine.swift](Gateway/Client/KMAWeatherGatewayEngine.swift), [KMAMockDataProvider.swift](Gateway/Mock/KMAMockDataProvider.swift) | 상위 페이지 순회, `NO_DATA` 1회 되감기, 슬롯 캐시·요청 합치기, 무인증 결정적 Mock 응답 공급자. |
| [WeatherCachePolicy.swift](YeongduWeather/Data/WeatherCachePolicy.swift), [WeatherGatewayClient.swift](YeongduWeather/Data/WeatherGatewayClient.swift), [WeatherRepository.swift](YeongduWeather/Data/WeatherRepository.swift) | 발표 주기 연동 캐시 정책, 제한 재시도·`429` 처리 게이트웨이 클라이언트, 앱·위젯 공용 `WeatherRepository` 및 `WeatherServiceFactory`. |
| [YeongduWeatherTests](YeongduWeatherTests), [project.pbxproj](YeongduWeather.xcodeproj/project.pbxproj), [YeongduWeather.xcscheme](YeongduWeather.xcodeproj/xcshareddata/xcschemes/YeongduWeather.xcscheme) | 앱·위젯 공통 소스 연결, `YeongduWeatherTests` 타깃 추가 및 공유 스킴 등록(5개 스위트, 22개 테스트). |

## 빌드 및 테스트 명령과 검증 결과

```sh
plutil -lint YeongduWeather.xcodeproj/project.pbxproj YeongduWeatherWidget/Info.plist
xmllint --noout YeongduWeather.xcodeproj/xcshareddata/xcschemes/YeongduWeather.xcscheme
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath /tmp/yeongduweather-phase2-test-dd CODE_SIGNING_ALLOWED=NO test
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' -derivedDataPath /tmp/yeongduweather-phase2-device-dd CODE_SIGNING_ALLOWED=NO build
```

- **단위·계약 테스트 통과** — iPhone 18 Pro 시뮬레이터(iOS 27.0)에서 Swift Testing 5개 스위트 **22개 테스트 전부 통과**(격자 변환·역변환·경계, JSON/XML 파싱·결측 센티널·민감정보 마스킹, 발표 시각·자정·연말 경계·1회 되감기, 실황·초단기·단기·중기 병합·체감온도 구분, 동일 격자 중복 요청 합치기·재시도·`429` 쿨다운·오프라인 폴백·90분/6시간 신선도).
- **통합 빌드 통과** — Debug 시뮬레이터 및 서명 없는 Release 기기용 빌드(`YeongduWeather.app` + `YeongduWeatherWidget.appex`, `APPLICATION_EXTENSION_API_ONLY = YES`) Swift 컴파일 경고 없이 성공.
- **미검증 사항 구분** — 기상청 실제 서비스 키 및 운영 게이트웨이 서버가 제공되지 않아 **실제 기상청 OpenAPI 네트워크 호출, 포털 회차별 실제 배포 지연 실측, 운영 트래픽 한도, 서명된 실기기 App Groups 공유 동작**은 미검증 상태다(현재 기본 구성은 `isMockData = true` 픽스처 모드로 동작).

## 미해결 문제와 다음 단계 작업 범위

1. **실제 API 계약 실측(키 주입 시)** — 개발용 게이트웨이 환경에 `KMA_SERVICE_KEY`를 주입하여 서울·도서·해상 경계 격자의 실제 응답 필드(초단기 `POP`/`SNO` 포함 여부, 단기 연장 구간 정성 코드, 중기 시작 일수 3일/4일 여부, 상세 디지털 중기예보 공개 엔드포인트 유무)와 포털 배포 지연을 검증한다.
2. **위치 및 대시보드 화면 연결** — `CoreLocation` 사용 중 일회성 위치 어댑터(`YeongduWeather/Location/`), 수동 지역 검색·선택(`MidTermRegionCatalog` 확장), `@MainActor @Observable` 대시보드 화면 모델과 현재·시간별·일별 기본 SwiftUI 화면을 `WeatherRepository`에 연결한다.
3. **위젯 타임라인 및 App Intents 연결** — App Groups 엔타이틀먼트 구성 후 `YeongduWeatherWidget`의 자리표시자 공급자를 `WeatherSnapshotStore(.readOnly)` / `WeatherRepository` 기반 타임라인과 지역 선택 `WidgetConfigurationIntent`로 확장한다.
