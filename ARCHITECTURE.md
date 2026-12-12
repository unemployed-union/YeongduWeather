# YeongduWeather 아키텍처

## 의존성과 디렉터리

SwiftUI 화면 → `@MainActor @Observable` 화면 모델(`WeatherAppViewModel` + 페이지별 격리 `PagePhaseBox`) → `WeatherRepository` → App Group 저장소(`AppGroupJSONFileIO`)와 내장 기상청 엔진(`EmbeddedGatewayWeatherClient` → `KMAWeatherGatewayEngine`). 화면 모델은 선택한 지역과 페이지별 격리 상태를 소유하며, 상세 화면(`ForecastDetailView`)은 순수 데이터·출처 모델(`ForecastDetailData`)을 소비한다. 저장소는 `actor`로 캐시·진행 중 요청을 관리한다. 공급자별 응답 변환은 내장 엔진에서 수행하며(향후 별도 서버형 게이트웨이 확장 계약으로 `GatewayHTTPWeatherClient` 유지), 앱·백그라운드·위젯은 동일한 전송 모델과 캐시·진단 계약을 공유한다.

```text
YeongduWeather.xcodeproj/         앱과 위젯 타깃, 공유 빌드 스킴
YeongduWeather/App/              앱 시작점                          [현재]
YeongduWeatherWidget/            WidgetKit 시작점과 Info.plist       [현재]
YeongduWeather/Features/         Dashboard, Locations, ForecastDetail
YeongduWeather/Location/         Core Location 어댑터와 국내 지역 판정
YeongduWeather/Data/             저장소, URLSession, 메모리 캐시
YeongduWeather/DesignSystem/     팔레트, 카드, WeatherBackdrop
Shared/                         좌표·날씨 모델, 공유 스냅샷, 딥 링크와 지역 의도
Gateway/                        기상청 어댑터, 정규화, 배포·관측 설정
YeongduWeatherTests/             Swift Testing, 고정 응답과 시계
YeongduWeatherUITests/           XCTest UI
```

후속 디렉터리는 첫 사용 시 생성한다. `Shared`의 순수 Swift 타입은 앱·위젯 두 타깃에 연결한다. 위치와 사용자 인터페이스는 각 진입점에 두며, 공통 코드에는 앱 전용 API가 들어가지 않는다. 게이트웨이는 별도 배포 단위의 설계상 위치이며 구현 언어와 호스팅은 기능 단계에서 정한다.

## 위치와 격자

1. 앱에서 사용자가 현재 위치를 선택하면 Core Location의 사용 중 권한을 요청하고 일회성 위치를 얻는다. 타임스탬프, 수평 정확도, 제한 시간과 좌표 유효성을 검사한다. 대략적 위치는 그 상태를 표시하고 수동 선택을 제공한다. 유효한 마지막 위치가 있으면 저장 시각과 함께 보여준다.
2. 유한한 WGS84 위·경도(도)를 KMA DFS Lambert conformal conic 격자로 기기에서 변환한다. 구면 반경 6371.00877 km, 격자 5 km, 표준위선 30°/60°, 기준 38°N/126°E, 기준점 `(43,136)`을 사용한다. 공식 격자표와 동일한 축·반올림을 검증한다. [기상청 격자영역 명세](https://apihub.kma.go.kr/getAttachFile.do?fileName=%2820240305%29%EB%8F%99%EB%84%A4%EC%98%88%EB%B3%B4+%EA%B2%A9%EC%9E%90%EC%98%81%EC%97%AD+%EC%A0%95%EB%B3%B4.pdf), [API허브 격자 변환](https://apihub.kma.go.kr/apiList.do?seqApi=10)
3. `nx=1…149`, `ny=1…253`은 배열 범위 검사에 사용한다. 범위 안의 국외·해상·결측 셀도 있으므로, 국내 육상 상품의 공식 행정구역·지원 격자 매핑과 응답 상태로 지원 여부를 판단한다. 경계·섬에서는 매핑표와 실응답을 검증하며, 비관측 셀을 인접 도시로 바꿔 표시하지 않는다.
4. 이름 표시는 날씨 조회 키와 분리한다. 국내 지역 카탈로그의 공식 코드/이름이나 기기 내 위치 이름 확인을 사용한다. 조회 키는 `GridCoordinate(nx, ny)`, 저장 지역 키는 안정적인 `LocationID`다. 같은 격자의 여러 지역은 예보 요청을 공유하고 표시 이름은 개별 보존한다. 중기·특보는 날짜가 명시된 독립 매핑표로 해당 지역 코드를 얻는다.

투영 계산에서 각도는 라디안으로 변환한다. `T(φ) = tan(π/4 + φ/2)`, `n = log(cos φ₁/cos φ₂)/log(T(φ₂)/T(φ₁))`, `F = cos φ₁ × T(φ₁)^n/n`, `ρ(φ) = (6371.00877/5) × F/T(φ)^n`, `θ = n × wrap(λ−λ₀)`를 사용한다. `wrap`은 경도 차이를 ±π로 정규화한다. `nx = floor(ρ sin θ + 43 + 0.5)`, `ny = floor(ρ(φ₀) − ρ cos θ + 136 + 0.5)`로 정수화한다. 소스에 옮긴 뒤 기준점, 모서리, 공식 행정구역표와 격자 반올림 경계를 테스트한다.

[Core Location 위치 권한](https://developer.apple.com/documentation/corelocation/requesting-authorization-to-use-location-services)

## 조회와 정규화

게이트웨이의 초기 계약은 `GET /v1/weather?nx=…&ny=…`이다. 기상청 URL은 서버 내부에 고정하고, 지역 코드를 추가할 경우 승인된 카탈로그 값과 섹션별로 검증한다. 성공 시 `schemaVersion`과 `WeatherSnapshot`을 반환한다. 일부 공급 실패 시 정상 섹션과 각 섹션의 상태를 전달한다. 미지원 격자, 자료 없음, 인증·구성 장애, 일시 장애와 트래픽 초과를 별도 분류한다.

- **회차 선택** — 그레고리안 `Asia/Seoul`에서 API의 발표 슬롯 및 관측된 배포 지연을 연산한다. 첫 개발에서는 후보 조회 시작점을 실황 HH:10, 초단기예보 HH:45, 단기 발표 10분 후로 두고 포털 첨부 가이드와 인증 호출로 조정한다. 계산한 발표 슬롯의 날짜를 `base_date`로 쓴다. 예를 들어 KST 02:05에는 단기 후보가 전날 23:00이다. 최신 회차 미등록이면 직전 회차를 한 번 조회한다. 인증·할당량 오류에는 회차를 되감지 않는다. 이 지연은 클라이언트의 조회 정책이며 제공처 보장 시각은 실측으로 확인한다.
- **전송** — `dataType=JSON`을 요청한다. HTTP 상태와 별도로 `header.resultCode`를 검사하고, 게이트웨이 XML 오류 응답도 해석한다. `totalCount`와 실제 누적 건수를 비교해 필요한 페이지만 가져온다. 페이지 내 발표·격자 불일치, 응답 중복과 손실을 감지한다. `429` 및 해당 API 제한 코드에서는 백오프와 지터를 적용하고 `Retry-After`가 있으면 따른다. [기상청 단기예보 조회 명세](https://www.data.go.kr/data/15084084/openapi.do)
- **시간** — 관측(`observedAt`), 발표(`issuedAt`), 유효(`validAt`), 수신(`fetchedAt`)을 별도로 저장한다. `fcstDate/fcstTime`은 KST에서 파싱하고, 전송과 저장에는 UTC ISO 8601을 쓴다. 날짜별 그룹은 KST 자정 기준이다. 발표 간격과 응답의 유효 시각 간격은 각각 유지한다.
- **값** — `category`와 공급 상품으로 디코딩한다. 온도 °C, 습도·강수확률 0–100%, 강수 mm, 적설 cm, 풍속 m/s, 풍향 °를 기본으로 한다. 측정 구간과 품질을 보존하고 표시 단위 변환은 UI 경계에서 한다. 명시적 무강수, 수치, 미만·이상·구간, 정성 코드, 결측을 분리한다. 공급자·필드별 결측 규칙을 적용해 정상적인 음수 기온을 보존하고 미지 코드는 미확인으로 해석한다.
- **병합** — 현재 기온·습도·강수형태는 실황 우선이다. 실황에 하늘 상태가 없으면 해당 시각을 포함하는 예보에서 가져오고 출처를 유지한다. 시간별 슬롯은 초단기 유효 구간에서 초단기 우선, 이후 단기다. 초단기에 값이 빠진 필드는 같은 유효 시각의 단기로만 보완하며 누락 슬롯은 그대로 둔다. 일 최고·최저는 제공된 TMX/TMN을 우선 사용한다. 중기 연동 시 단기와 중기를 KST 날짜별로 합치고 광역 값을 표시한다. 오전·오후가 다르면 두 상태를 보존한다. 범주의 상한이나 확률을 임의로 대표값으로 환산하지 않는다.

`WeatherSnapshot`은 격자, 관측 `CurrentConditions?`, 정렬된 `HourlyForecast[]`, KST 날짜 단위 `DailyForecast[]`, 추후 `WeatherAlert[]`와 섹션 상태를 담는다. 값의 공급 제품·발표·유효시각을 따라갈 수 있어야 한다. `WeatherCondition`은 하늘·강수·번개를 독립적으로 유지하고, 화면에서 대표 상태를 선택한다.

## 앱·위젯의 캐싱과 갱신

1. **게이트웨이** — `(상품, 격자/지역 코드, 발표 회차)`로 원본을 중복 제거하고 같은 키의 진행 중 요청을 합친다. 섹션과 정규화 스키마 버전으로 캐시와 ETag를 관리한다. 조회가 몰리는 발표 경계에는 지터와 호출량 제한을 둔다. 최신 회차 미등록은 짧게 캐시한다. 인증 실패는 정상 자료처럼 캐시하지 않는다.
2. **앱** — 메모리에서 즉시 그린 뒤, App Group 파일의 마지막 정상 스냅샷과 조건부 HTTPS 응답 순으로 갱신한다. 앱 진입·지역 이동(디바운스 후)·수동 갱신·기회가 주어진 백그라운드 실행(`WeatherBackgroundRefreshManager.handleAppRefreshTask`)에서 필요 시 가져온다. 동일 격자 요청을 합치고, 지역 이동 후 완료된 이전 요청은 그 지역 저장에만 쓴다. 선택 페이지는 스와이프 정착 후 백그라운드로 지연 저장하고 `.inactive`/`.background` 전환 시 즉시 플러시한다.
3. **공유 저장** — 두 타깃에 동일한 App Groups Capability와 등록한 ID를 설정한다. 앱은 `Caches/Weather/v1/` 아래 격자별 JSON(`WeatherSnapshotStore`), App Group의 Application Support 아래 버전이 있는 지역 상태(`SavedLocationsStore`), 설정(`WeatherPreferencesStore`), 갱신 진단(`WeatherRefreshDiagnosticsStore`)을 공통 `AppGroupJSONFileIO`(락 동기화 + 임시 파일 쓰기 + 원자 교체 + `completeUntilFirstUserAuthentication` 보호)로 관리한다. 정밀 위·경도 이력은 저장하지 않는다. 파일이 삭제되거나 스키마가 다르면 캐시 미스로 복구한다. 슬롯별 오래된 응답은 새 섹션을 덮어쓰지 않는다. 사용 시간과 용량 기준으로 스냅샷을 정리하고 지역·개인정보 삭제 시 관련 참조를 제거한다. [Apple App Groups 설정](https://developer.apple.com/documentation/xcode/configuring-app-groups)
4. **위젯** — `WidgetConfigurationIntent`의 `AppEntity`와 `EntityQuery`에서 저장 지역을 선택한다. `AppIntentConfiguration`과 `AppIntentTimelineProvider`는 설정별 같은 격자 스냅샷을 우선 읽고, 공유 Keychain의 인증키로 보수적 주기 내 독립 기상청 갱신(실황 전용 빠른 경로 및 신선 중기 보존 포함)도 수행한다. 시각별 예보 엔트리를 만들고 `.after`로 보통 30~60분 후 재조회 기회를 요청한다. 앱은 실제 기상 데이터나 지역/설정이 변경된 뒤에만 `WidgetCenter.reloadTimelines(ofKind:)`를 요청한다. 위치 옵션은 우선 마지막으로 확인한 격자·확인 시각을 사용하며 `NSWidgetWantsLocation` 및 `authorizedForWidgetUpdates`도 확인한다. 위젯 링크의 지역 ID와 상세 지표 쿼리(`metric=...`)는 앱 카탈로그 및 지원 지표에 대조한다. [구성형 위젯](https://developer.apple.com/documentation/widgetkit/making-a-configurable-widget), [WidgetKit 갱신](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date), [위젯 위치 접근](https://developer.apple.com/documentation/widgetkit/accessing-location-information-in-widgets)

신선도는 갱신 성공 여부 및 자료 시각을 기준으로 섹션마다 계산한다. 첫 정책으로 실황은 관측 후 90분이 지나면 시각과 함께 오래된 자료로 표시하고, 6시간이 지나면 현재값을 숨긴다. 예보는 유효 시각이 지난 슬롯을 제외하고, 기대하는 최신 회차가 아직 없거나 갱신에 실패하면 저장 자료 표기를 붙인다. 만료된 특보는 활성 목록에서 제거하고 최신 상태를 조회하지 못하면 확인 불가를 표시한다. iOS의 위젯 갱신 예산과 백그라운드 일정에 따라 요청한 시각은 지연될 수 있다. [WidgetKit 갱신](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date), [BackgroundTasks 예약](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate)

### 오늘 상세 기록

- `ForecastDetailView`는 오늘의 수치 지표를 열면 기존 스냅샷과 디스크 기록을 먼저 표시한다. `WeatherRepository.refreshDetailHistory`는 기존 인증 및 배포 시각 정책을 재사용해 빠진 정시 실황만 가장 최근 회차부터 조회한다. 동일 격자·날짜의 요청을 합치고 상세 기록 API는 한 번에 한 요청만 수행한다. 무자료 실황은 30분 후, 예보 결측은 마지막 조회 1시간 후 다시 확인할 수 있다. 네트워크·인증 오류는 조회를 멈추고 캐시를 보존한다. 호출 제한에는 기존 저장소 쿨다운을 적용한다.
- 하늘 상태와 강수확률은 보관한 초단기·단기예보를 우선 재사용한다. 빠진 시각은 전날 23시 단기예보와 필요 시 한 회차 이전 발표분에서 보완한다. `ForecastDetailDay`는 유효 시각별로 기상 요소를 독립 선택한다. 실황과 예보가 겹치면 실황 값을 우선하고, 지난 시각의 예보는 해당 시각 전에 발표된 자료의 출처를 표시한다. 체감온도는 기존 산출식과 범위 표시로 처리한다.
- `WeatherSnapshotStore`는 앱이 저장하는 정상 스냅샷의 당일 기록을 `Caches/Weather/v1/detail/`의 격자별 JSON으로 보관한다. 파일은 KST 날짜와 관측시각, 예보 유효시각·발표회차·출처를 보존한다. 날짜가 바뀌면 오늘 기록만 읽으며, 이전 날짜 파일은 갱신 또는 기존 캐시 정리 시 제거한다. 앱 실행·지역 전환·백그라운드·위젯의 조회 경로에는 과거 자료 네트워크 호출이 없다.

## 에어코리아 미세먼지

- 에어코리아는 기본값이 꺼진 앱 전용 공급자다. `AirKoreaProvider`가 공공데이터포털 HTTPS 전송, 키 인코딩, 오류 봉투만 기존 코드와 공유한다. 측정소, 1시간 관측, 일별 등급 예보의 모델은 별개이며 기상청 스냅샷과 위젯 타깃에 포함하지 않는다. 인증키는 기존 키 재사용 또는 독립 Keychain 서비스에 저장한다. 설정에서 두 API 활용 여부를 각각 확인한다.
- `getMsrstnList?ver=1.1`에서 WGS84 경도 `dmX`와 위도 `dmY`를 읽는다. 공식 문서상 1.1 이전에는 두 값의 위치가 반대다. 근접 목록 API의 TM 중부원점·도로명주소 좌표 입력은 사용하지 않는다. 저장 지역의 공식 대표 좌표와 현재 세션의 위치 좌표를 사용하며, 오래된 현재 위치 기록은 기존 DFS 격자 중심을 WGS84로 역변환한다. 정밀 위치는 파일에 기록하지 않는다. 20km 이내에서 알려진 시도와 일치하는 측정소만 고려한다. 거리, 도시대기 측정망, 두 항목 지원 여부로 우선순위를 정하고, 점검·결측 때 후보를 최대 3개까지만 확인한다. 표시에는 실제 측정소명과 기준점에서의 거리를 포함한다.
- 관측은 `getMsrstnAcctoRltmMesureDnsty`의 `dataTerm=DAILY`, `ver=1.4`를 사용한다. `pm10Value`, `pm25Value`와 품질 플래그를 읽고, 농도에 국내 등급표를 적용한다. 두 항목 중 더 나쁜 유효 등급을 대표 상태로 표시한다. 24시간 이동농도·제공처 등급·CAI는 계산에 섞지 않는다. 지역 예보는 `getMinuDustFrcstDspth`의 `informCode` 및 KST `searchDate`와 `getMinuDustWeekFrcstDspth`의 날짜별 등급을 사용한다. 강원·경기 분할 권역을 공식 목록으로 판정하고, PM2.5 장기 구간에 넓은 권역 자료만 있으면 해당 권역명을 붙인다.
- `AirKoreaRepository`는 기존 원자적 JSON I/O를 사용하여 앱 Caches 아래 별도 파일에 측정소 목록 7일, 측정소별 관측 1시간, 오염물질별 예보 3시간과 PM2.5 주간 예보 6시간을 캐시한다. 지역 매핑은 메모리에서 1시간 재사용한다. 동일 요청을 합치며 마지막 대기자가 취소되면 전송을 취소한다. 네트워크·인증 오류에 5분 재호출 간격을 두고 호출량 초과 시 서버 지시 또는 1시간을 사용한다. 90분 넘은 관측은 오래된 자료로 표시하며 6시간 지난 농도는 현재값에서 제외한다. 카드 로딩은 전경에서 선택 페이지가 350ms 유지된 뒤 실행한다. 기존 백그라운드 기회에는 선택 지역 관측 한 곳을 병렬 수행하고, 지역별 예보는 상세 화면에서 요청한다.
- 포털의 개발계정 기본 한도는 두 서비스 각각 500이다. 관측은 에어코리아의 1시간 집계 자료이며, 일별 예보는 에어코리아가 안내한 05·11·17·23시 발표를 사용한다. 앱의 캐시 수명은 제공처 배포 직후 가용성을 보장하지 않는다. [대기오염정보·20260630 기술문서](https://www.data.go.kr/data/15073861/openapi.do) · [측정소정보·20260630 기술문서](https://www.data.go.kr/data/15073877/openapi.do) · [에어코리아 발표 시각](https://airkorea.or.kr/web/smsService) · [공식 예보 권역](https://www.airkorea.or.kr/web/board/5/1171/?pMENU_NO=21)

## 인증 정보와 개인정보

- 최초 실행 및 설정에서 후보 키로 단기·중기·특보를 각각 조회한다. 단기예보 데이터 검증에 성공하면 교체할 수 있다. 연결 상태와 확인 시각만 로컬 설정에 저장한다.
- `KMAKeychainStore`는 앱과 위젯이 공유하는 Keychain Sharing 그룹(`$(AppIdentifierPrefix)xyz.yeongdu.yeongduweather.shared`) 및 `afterFirstUnlockThisDeviceOnly` 접근성을 사용하여 첫 잠금 해제 이후 백그라운드·위젯 프로세스에서도 안전하게 조회한다. App Group 등록 플래그(`KMAWidgetSetup`)도 함께 동기화한다.
- 직접 요청은 비영구 URLSession을 사용하고 리디렉션을 거부한다. 키는 쿼리 값으로 한 번만 인코딩한다. 로그와 화면 오류에는 요청 URL과 응답의 자유 형식 오류 문자열을 전달하지 않는다.
- 기상 특보는 설정에서 전국의 최근 발표 목록을 표시한다. 현재 발효 여부나 사용자의 지역에 해당하는 특보를 목록 제목에서 추정하지 않는다.

## 테스트 전략

| 수준 | 도구와 시나리오 |
| --- | --- |
| 단위 / 결정적 | Swift Testing과 고정 시계로 기준점·공식 격자표·섬·경계·격자 밖과 잘못된 입력을 검사한다. 02:10 전후, 월말·연말·자정·사용자 시간대 변경, 발표 지연, 중복·결측·페이지 누락, 알 수 없는 코드, 강수·적설 범위와 실제 0, 초단기·단기 겹침과 일 구간을 검사한다. |
| 계약 / 저장소 | 비밀을 제거한 JSON·XML 공급자 픽스처, `URLProtocol`과 임시 App Group 대체 디렉터리를 사용한다. 429, 네트워크 실패, 재시도, 이전 회차, 부분 성공, 스키마 불일치, 원자 쓰기 중 읽기, 이전 응답 역전, 위치 변경·삭제 후 스냅샷을 검사한다. |
| UI / 시뮬레이터 | XCTest UI에서 주입한 지역·권한·응답 상태를 사용한다. 최초 화면, 권한 거부 후 수동 선택, 로딩·오프라인·재시도, 시간별 스크롤·상세, 지역 딥 링크를 검사한다. 라이트·다크와 큰 글자 화면을 확인하며 실제 위치/네트워크 검증 기록과 구분한다. |
| 통합 / 실기기 | 키를 서버에 주입하고 서울·제주·경계 셀로 API의 최신 회차 도착, 필드·쿼터·페이지 동작을 확인한다. 서명된 앱·위젯의 App Group, 여러 지역 위젯, 일부 미조회 시 표시, 여러 날의 갱신 간격, 잠금 후 복구, Core Location 권한·이동을 확인한다. Instruments로 장면 프레임과 에너지 사용을 측정한다. |

테스트 타깃을 추가하면서 공유 스킴에 등록한다. 이후 `xcodebuild test -scheme YeongduWeather -destination 'platform=iOS Simulator,id=<UDID>'`로 로컬·CI 테스트를 실행할 수 있다. 현재 스킴의 검증 방법과 실행 결과는 [HANDOFF.md](HANDOFF.md)에 기록한다.
