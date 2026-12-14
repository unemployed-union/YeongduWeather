# YeongduWeather 성능 분석 및 개선 보고서

## 메인 카드 재질 (2026-12-14)

- 기존 thinMaterial과 날씨별 색상, 외곽선 조합에서 ultraThinMaterial 한 겹과 흰색 5.5%로 변경했다. 기존 접힘 도형과 카드 전체 페이드만 사용한다. 블러 반경 계산, 별도 제목 배경, 오프스크린 합성 그룹을 추가하지 않았다.
- 별도 Mock 앱의 iPhone 18 Pro iOS 27.0 Release 시뮬레이터에서 변경 전후 GlassTests.testCards를 실행했다. 낮·밤에 동일한 세로 드래그와 서울→부산 이동 후 캡처를 비교했다. 전체 너비·2열 카드, 제목만 남은 행과 다음 행의 겹침에서 외곽선 없이 둥근 표면과 내부 구분선을 확인했다. 투명도 줄이기는 테스트 앱에서 분기를 강제했다.
- 실기기 연결 실패로 CPU·GPU 비용과 프레임 시간은 비교하지 못했다. 연속 페이드의 깜빡임, 흐림·비·눈·안개·일출·일몰 배경 및 실제 접근성 설정은 추가 확인 대상이다.

> 작성일: 2026-12-02 (KST)
> 대상: 메인 화면(`WeatherDashboardView`) 및 날짜별 상세 화면(`ForecastDetailView`) 좌우 전환·스크롤 성능

## 날짜별 상세 화면 좌우 스와이프 프레임 병목 최적화 (2026-12-13)

- **기준 및 측정 환경**: 기준 `1eee03c`. macOS 호스트, Xcode 27.2, `iPhone 18 Pro Simulator (iOS 27.0)`의 **Release 빌드**(`XCTAutomationSupport` 제외)에서 동일 10일(단기 4일 밀집 시간별 5종 차트 + 중기 6일) 픽스처로 드래그 단계(`CACurrentMediaTime`), 정착 프레임 간격(`CADisplayLink`), 메모리(`task_vm_info.phys_footprint`), `xcrun xctrace --template 'Time Profiler'`(스와이프 구간 3.5~12.0s)를 전후 동일 조건으로 실측했다.
- **실측으로 특정한 실제 병목 원인**
  1. **SwiftUI `Animatable` + `.offset(x:)` 및 `CGDrawingLayer` 픽셀별 CPU 재래스터화**: 기존 `ForecastPresentedOffset: Animatable`이 정착 매 프레임 메인 스레드에서 `body`와 `.onChange(of: x)`를 실행했고, 드래그·정착 중 `ZStack.offset(x:)`가 `_UIHostingView.layoutSubviews()`(33.3%), `AG::Graph::UpdateStack::update()`(42.5%), `weatherChartScrubbing` `GeometryReader` 및 `CGDrawingLayer.draw(in:)` / `CABackingStoreUpdate_`(24.3%)를 매 프레임 유발했다. (중간 검증에서 바깥 `UIScrollView`를 써도 `_UIScrollViewScrollObserver`를 통해 `_UIHostingView`가 매 픽셀 `CGDrawingLayer`를 잘라 재래스터화함이 `Time Profiler`로 확인되었다.)
  2. **화면 밖 차트 일괄 동기 생성 & 3페이지 고정 윈도우**: 비지연 `VStack` + `.fixedSize`로 3페이지 × 5~7개 `Chart`를 모두 즉시 생성해 초기 마운트 `2,633.82ms`, `내일→모레` 등 신규 이웃 진입 시 `143~153ms` 스파이크가 발생했고, 3페이지 초과 시 `오늘`이 파기되어 왕복 시 재구성되었다.
  3. **중복 데이터 계산 및 `selectedDay` 광역 무효화**: `selectedDay` 변경 시 `ForecastDetailView.body` 전체가 재평가되며 `supports()`(13개 주제 × 11일), `dateOptions.filter`, `apparentTemperatureSpan`, `collectedProvenances`, 접힌 `DisclosureGroup` 행 계산이 반복되었다.
- **적용한 최적화**
  - **페이징 엔진 교체 (`ForecastPagingViewController`)**: 바깥 `UIScrollView`와 SwiftUI `Animatable` 오프셋을 제거하고 일반 `UIView` 스테이지(`stageView`)의 `CALayer.transform`(`CATransaction` 비활성화) + `UIPanGestureRecognizer`(1.6배 수평 판정·차트 플롯 양보) + `UIViewPropertyAnimator`(기존 `ForecastDaySwipe.settling` 곡선·중단 가능·방향 반전·가장자리 저항 유지)로 교체했다.
  - **최대 5페이지 LRU `UIHostingController` 풀 & 유휴 이웃 프리워밍**: `active ± 1`을 보호하면서 최근 방문 최대 5페이지를 재사용하고, 미방문 이웃은 정착 완료 후 다음 런루프 턴에 1개씩 순차 프리워밍(드래그로 즉시 진입 시 즉각 마운트)한다.
  - **정적 `Chart` Metal 텍스처 캐싱 (`ForecastDetailChart`)**: 순수 정적 벡터 `Chart` 계층에만 원본 Retina 해상도 `.drawingGroup()`을 적용하고 `conditionIcons`, `ForecastDetailSelectionGuide`, `ForecastHorizontalPan`, `SpatialTapGesture`를 바깥 `.overlay`로 분리하여 스와이프 및 차트 스크러빙 중 `CGDrawingLayer` CPU 재래스터화를 제거했다. `ForecastPlotFrames` `PreferenceKey`도 제거했다.
  - **`LazyVStack` 지연 카드 생성 & 사전 계산 캐시 (`ForecastDetailCache` / `ForecastDetailChartModel`)**: 각 페이지 `ScrollView` 본문을 `LazyVStack`으로 전환하고 `ForecastSupplementalDisclosure`는 펼칠 때만 24시간 행을 계산한다. `ForecastPagerState`로 `selectedDay` 관찰을 상단 `ForecastDateHeader`로 격리하고 `OSSignposter(category: "ForecastDetailPerformance")`를 추가했다.
- **수정 전후 실측 비교 (Release, iPhone 18 Pro Simulator)**

| 측정 항목 | 수정 전 (`1eee03c`) | 수정 후 | 변화 |
|---|---:|---:|---:|
| `tomorrow_to_today` 드래그 평균 / 최대 | `28.17 ms` / `40.36 ms` | **`0.20 ms` / `0.24 ms`** | **141× 단축 (`-99.3%`)** |
| `cancel_return` 드래그 평균 / 정착 히치(>18.5ms) | `26.92 ms` / `4회` | **`0.17 ms` / `0회`** | **158× 단축 · 히치 0** |
| `tomorrow_to_day2` 드래그 평균 / 최대 | `29.45 ms` / `42.57 ms` | **`0.16 ms` / `0.20 ms`** | **184× 단축 (`-99.5%`)** |
| `day2_to_day3` 드래그 평균 / 최대 | `27.42 ms` / `34.30 ms` | **`0.14 ms` / `0.18 ms`** | **196× 단축 (`-99.5%`)** |
| `short_to_mid` 드래그 평균 / 최대 | `22.90 ms` / `31.41 ms` | **`0.28 ms` / `1.97 ms`** | **82× 단축 (`-98.8%`)** |
| `roundtrip_20swipes` 드래그 평균 / 최대 | `25.44 ms` / `54.77 ms` | **`0.31 ms` / `1.28 ms`** | **82× 단축 (`-98.8%`)** |
| `roundtrip_20swipes` 정착 최대 / 총 히치(>18.5ms) | `153.39 ms` / **`94회`** | **`16.67 ms` / `0회`** | **히치 100% 제거** |
| `apparent_6swipes` 드래그 평균 / 최대 | `6.49 ms` / `21.72 ms` | **`0.31 ms` / `2.29 ms`** | **21× 단축 (`-95.2%`)** |
| 초기 마운트 (`mount_ms`) | `2,633.82 ms` | **`1,484.75 ms`** | **-43.6%** |
| 메모리 (`phys_footprint`) 마운트 후 / 스와이프 후 | `64.77 MB` / `72.72 MB` | **`33.78 MB` / `45.39 MB`** | **-47.8% / -37.6%** |
| `Time Profiler` 활성 CPU 표본 (3.5~12.0s) | `3,657` | **`709`** | **-80.6%** |
| `Time Profiler` `CGDrawingLayer.draw` / `CABackingStoreUpdate_` | `613` / `889` | **`9` / `14`** | **-98.5% / -98.4%** |
| `Time Profiler` `_UIHostingView.layoutSubviews` | `1,218` | **`85`** | **-93.0%** |
| `Time Profiler` `weatherChartScrubbing` / `ForecastDetailView.body` | `42` / `13` | **`0` / `0`** | **완전 제거** |

- **남은 제약 및 실기기 미검증 항목**: 연결된 실기기(`송영우의 iPhone`)가 Offline 상태여서 실기기 60/120Hz ProMotion Animation Hitches, 실제 손가락 터치 연속성, 시트 당겨 닫기 체감 및 실시간 API 응답 중 전환은 미검증 상태다. 최초 방문 이웃 페이지가 화면에 처음 1pt 진입하는 첫 프레임(`today_to_tomorrow` max `65.81ms`, 이후 왕복 `0.20ms`)에는 Metal 텍스처 최초 래스터화 비용이 1회 발생한다.

## 날짜별 상세 화면의 오늘 복귀 (2026-12-13)

- 기준 `6f203ef`. iOS 27.0 iPhone 18 Pro 시뮬레이터의 임시 Debug 앱에서 같은 11/26 고정 자료로 `testSettle`을 비교했다. 80pt 취소, 180pt 양방향 왕복, 85pt 빠른 전환 순서다. `xcrun simctl io … recordVideo` 녹화를 프레임별로 확인했다. 수정 전 오늘 복귀 시 기온 카드 상단이 9.313초 246pt → 9.363초 301pt → 9.438초 246pt로 움직였다. 오늘 과거 자료 확인 표시가 위에 삽입된 프레임과 일치했다. 수정 후 복귀 직후와 다음 입력 직전 모두 246pt였다.
- 별도 메모리 카운터로 같은 시나리오를 전후 1회씩 집계했다. 과거 자료 조회 흐름 2→1회, 페이지 본문 평가 7→4회, 차트 초기화 66→24회, 차트 본문 평가 42→24회, 페이지 등장/이탈 4/1→3/0회였다. pan 표본은 140→99개로 달랐다. 조회 횟수는 네트워크 요청 수와 다르다. 연속 드래그 중 차트 초기화는 관찰되지 않았고, 정착 후 불필요한 날짜 재생성과 로딩에 따른 재배치가 확인됐다.
- 시트에서 오늘 자료를 한 번 갱신하고 변경된 자료에 의존하는 페이지만 갱신한다. 항목별 차트 구성은 페이지 입력 변경 시 한 번 준비한다. 날짜 양 끝에서도 최대 세 슬롯을 재사용한다. `TabView(.page)`와 가로 `ScrollView`는 그래프와 제스처 조정이 필요하고 UIKit의 `UIPageViewController`와 `UIScrollView`는 페이지 호스팅과 세로 높이 동기화까지 바뀐다. 이번 원인은 조회 수명과 레이아웃에 있어 기존 방향 인식과 정착 처리를 유지했다.
- 수정 후 반복 왕복 중 `xcrun xctrace record --template 'Time Profiler' --device <simulator> --attach <pid> --time-limit 10s`로 수집했다. 메인 스레드 6,393개 표본 중 5,202개에 XCTAutomationSupport가 포함됐다. 자동화 부하가 크고 녹화 시각도 일정하지 않아 이 결과로 프레임 개선을 단정할 수 없다. 연결 기기의 개발자 모드가 꺼져 있어 60/120Hz 실기기 프레임 시간, GPU 합성 및 개별 끊김의 원인별 비용은 미측정이다.

## 날짜별 상세 페이지 전환 (2026-12-13)

- 수정 전 `ForecastDayPager`는 선택일 본문과 이웃 overlay가 별도 트리였다. 정착 때 이웃이 본문으로 재생성되고 선택일 변경을 관찰해 전체 항목의 축을 다시 계산했다. 가로 pan 입력이 연속되는 동안에는 차트 생성이 관찰되지 않았다. 드래그마다 애니메이션이나 API 호출을 실행하는 코드도 없었다.
- 날짜 ID로 최대 세 페이지를 유지하고 선택일만 높이와 터치 영역을 제공한다. `ForecastPageContent`는 입력이 같으면 재사용하고 표시할 항목에서만 축을 만든다. 중첩 가로 스크롤러는 그래프 조작 및 세로 시트와 다시 경쟁할 수 있어 검증된 방향 인식기와 단일 이동량을 유지했다.
- 임시 Mock 앱의 iPhone 18 Pro 시뮬레이터 Debug XCTest `testChartScrubbingAndStableSummary`를 전후 각 1회 실행했다. 상세 진입부터 그래프 조작, 날짜 이동·취소, 온도 전환, 닫기까지 메모리에 기록한 차트 init 호출 613→283회, body 평가 513→218회, 페이지 onAppear 17→11회였다. pan 콜백은 107→132회로 입력 표본 수가 달랐다. 호출 횟수는 프레임 시간이나 끊김의 직접 측정치가 아니다.
- 연결 iPhone 개발자 모드가 꺼져 있어 실기기 Release의 Animation Hitches, CPU·GPU, 60/120Hz 화면 추종 지연과 빠른 방향 반전은 미측정이다.

## 둥근 카드 접힘

2026-12-12 (KST). 비교 기준은 `a322b14`다. 기존 스크롤 뷰의 직사각형 상단 클립이 카드 모서리를 잘랐다. 고정 제목에는 카드 소재와 별개로 날씨 틴트를 진하게 합성해 밝은 띠와 흐린 경계가 생겼다.

- 고정선 아래에 남는 카드 높이로 기존 둥근 표면, 테두리, 콘텐츠의 표시 범위를 결정한다. 제목이 고정된 동안 본문은 스크롤을 따라 제목 아래에서 접힌다. 카드 끝이 가까워지면 현재 제목을 밀어 올리며 표시 표면도 함께 줄어든다. 접힌 상태에도 기존 배경 소재와 틴트를 한 카드 표면에 적용한다.
- `onGeometryChange`는 전체 너비 카드당 한 번, 정보 카드 행당 한 번 연결한다. 접히기 전과 완전히 지나간 뒤에는 결과가 고정된다. 2열 행은 본래 레이아웃 높이를 유지하며 각 카드에 같은 접힘 위치를 전달한다. 제목 오프셋, 본문 클립, 표면을 담당하는 로컬 수정자만 그 값을 읽는다. 기존 소재와 스크롤 위치로 효과를 구동하며, 날씨 모델은 접힘 상태를 구독하지 않는다.
- iPhone 18 Pro 시뮬레이터(iOS 27.0)에서 같은 낮 고정 데이터와 드래그로 수정 전후를 비교했다. 10일 예보의 밝은 띠와 직각 상단이 사라지고, 야간에는 바람·습도와 강수확률·강수량 카드의 좌우가 함께 접혔다. 역방향 빠른 스와이프, 지역 전환, 상세 진입·복귀와 접근성 큰 글자에서도 확인했다. 하단 여백을 늘린 테스트 전용 앱에서 단독 낙뢰 카드와 중기 기상전망의 접힘, 인증키 미설정 미세먼지 카드의 상세 진입을 확인했다.
- 기존 지역 전환 Debug 모델 테스트의 형제 페이지 관찰 무효화, 로딩 왕복, 위젯 리로드와 위치 재요청은 각각 0회였다. 모델 검증은 화면 합성을 포함하지 않는다. Instruments의 Animation Hitches는 시뮬레이터에서 지원되지 않았고 연결된 iPhone 16 Pro는 개발자 디스크 이미지가 장착되지 않은 상태였다. 실기기 60/120Hz 프레임 시간, 메모리, CPU/GPU 및 SwiftUI 갱신 횟수의 전후 차이는 미측정이다.

## 스크롤 시각 효과 복원 및 재측정

2026-12-02 (KST). 비교 기준은 에어코리아 연동 이후 `27eba70`이다. `828880b`는 확장 상태에도 적용되던 전체 알파 마스크를 걷어내고 배경의 중복 타임라인 실행을 줄였다. 임계점에서 전환되는 요약 헤더는 최적화 이전에도 동일했고, 시간별·일별 카드의 고정 제목은 해당 이력에 없었다.

- `onGeometryChange`가 지역명 프레임에서 152pt 구간의 진행도를 계산한다. 페이지별 상태는 지역 제목·요약과 확장 상세에만 연결된다. 대비를 위해 색을 덧씌우던 시안은 스크롤의 직사각형 표시 영역을 제한하는 방식으로 바꿔 기존 하늘이 상단까지 이어지게 했다. 요약이 정착하면 클리핑 경계는 고정된다. 같은 스크롤 뷰를 유지하므로 텍스트 전환이나 새 데이터로 스크롤 뷰가 교체되지 않는다.
- 기존 `WeatherCardContainer`에서만 제목 위치를 조정하며 시간별·일별 예보에 한정한다. 제목은 카드 상단에 접근할 때만 움직이고 카드 끝에 도달하면 카드와 함께 밀려난다. 제목 띠에는 짧은 그라데이션을 사용한다. 날씨 파싱이나 전역 화면 모델은 스크롤 위치를 구독하지 않는다.
- iOS 17 대상의 `onGeometryChange`를 사용한다. 인접 ±2페이지 마운트 정책, 지역별 관찰 격리, 선택 지역 저장 디바운스와 배경 애니메이션 정지 정책을 유지한다.

### Release 지역 전환 비교

동일한 iPhone 18 Pro 시뮬레이터(iOS 27.0)에서 `LocationsAndDashboardViewModelTests/measureDashboardSwipePerformanceMetrics()`만 각각 한 번 실행했다. 21회 전환 시 `selectedPage` 동기 할당 시간을 재는 모델 테스트이며, 화면 합성이나 프레임 시간은 이 수치에 포함하지 않는다.

| 측정 항목 | 변경 전 | 변경 후 |
|---|---:|---:|
| 지역 전환 동기 평균 | 0.008 ms | 0.017 ms |
| 지역 전환 동기 최대 | 0.028 ms | 0.085 ms |
| 형제 페이지 관찰 무효화 | 0 | 0 |
| 로딩 상태 왕복·위젯 리로드·현재 위치 재요청 | 0·0·0 | 0·0·0 |

단일 실행에서 동기 할당 시간은 증가했다. 변경은 뷰에서 이루어졌고 이 테스트는 뷰 렌더링을 포함하지 않으므로, 이 차이의 원인이나 실제 스크롤 성능 유지는 이 결과로 판단할 수 없다.

별도 번들에 고정 날씨를 공급한 UI 테스트로 확장·중간·축소 상태, 예보 제목 위치, 시간별 가로 스크롤, 상세 화면 복귀, 서울과 부산 사이의 위치 독립성을 검증했다. 실기기 iPhone 16 Pro가 연결 목록에서 사용할 수 없는 상태여서 ProMotion·실기기 히치, 메모리, CPU/GPU, SwiftUI 업데이트 횟수는 측정하지 않았다.

## 1. 발견된 병목 원인

코드 정밀 분석과 Debug/Release 시뮬레이터 계측을 통해 메인 화면 지역 전환 시 프레임 저하 및 미세 끊김을 유발하던 6가지 핵심 원인을 확인했다.

1. **스와이프 도중 메인 스레드 동기 디스크 I/O 및 불필요한 위젯 리로드 XPC (`WeatherAppViewModel.swift`)**
   - `selectedPage`가 변경될 때마다 `didSet`에서 `@MainActor` 동기 경로로 `persistLocationsState()`를 호출했다.
   - 매 스와이프마다 JSON 인코딩(`prettyPrinted`), 임시 파일 생성, `replaceItemAt` 디스크 교체 및 `WidgetCenter.shared.reloadTimelines`(위젯은 현재 선택 페이지에 의존하지 않음)가 실행되어 Release 빌드 기준 단일 `selectedPage` 전환에서 평균 `5.848 ms`, 최대 `35.369 ms`(120Hz 기준 4프레임 초과)의 메인 스레드 지연을 유발했다.
2. **단일 `@Observable` 딕셔너리 기반 광역 무효화 및 캐시 적중 시 `.loading` 상태 왕복 (`WeatherAppViewModel.swift`)**
   - `pagePhases: [WeatherPageSelection: PageWeatherLoadPhase]` 딕셔너리 하나를 모든 `LocationWeatherPageView`가 구독하여, 한 지역의 로딩/갱신 상태가 바뀌면 마운트된 **모든 형제 페이지**의 SwiftUI 관찰이 동시에 무효화되었다(`2/2` 팬아웃).
   - 이미 최신 캐시가 있는 지역으로 스와이프할 때도 `refreshSavedLocation`이 무조건 `.loading(existing:)`으로 전환한 직후 `.loaded`로 복귀하여 매 스와이프마다 불필요한 이중 상태 전환(`21/21`회)을 발생시켰다.
   - 빠른 연속 스와이프 시 중간 경유 페이지의 `Task`가 취소되지 않고 동시 실행되었으며, `.currentLocation` 재방문 시 직전에 확인된 위치임에도 `requestCurrentLocation()`(GPS/역지오코딩)을 매번 재호출했다(`3/3`회).
3. **`DomesticLocationCatalog.shortDisplayName(for:)` 최초 호출 시 메인 스레드 3,837행 정규식 파싱 (`DomesticLocationCatalog.swift`)**
   - `LocationWeatherPageView`의 지역 제목 표시(`shortDisplayName`)가 전체 검색 인덱스(`searchableByID` → `searchableItems`)를 초기화했다.
   - 이 과정에서 전국 3,837개 행정구역 TSV에 대해 Swift Regex(`/^(.+시)([^ ]+구)$/`, `/^(.+?)(?:제)?[0-9]+동$/`), `KMAGridConverter` 삼각함수, Unicode 정규화(`precomposedStringWithCanonicalMapping`), 계층 경로 카테시안 곱(`searchPaths`)이 메인 스레드에서 동기 실행되어 Release `5,164.135 ms`(Debug `17,003.667 ms`)의 콜드 스톨을 유발했다.
4. **배경 `WeatherAtmosphereView`의 테마 전환 시 파괴·재생성 및 프레임당 27회 그라디언트·경로 재생성 (`WeatherBackdrop.swift`)**
   - 서로 다른 날씨 테마의 지역으로 전환할 때 `WeatherAtmosphereView`에 붙은 `.id(theme.kind).transition(.opacity)` 때문에 기존 `TimelineView`+`Canvas`와 새 `TimelineView`+`Canvas`가 0.65초 동안 동시에 중복 실행되었다.
   - `drawClouds`가 프레임마다(12fps) `Path(ellipseIn:)` 및 동일한 `Gradient(stops:)` 셰이딩을 최대 27회 반복 생성했다.
   - 또한 날짜별 상세 시트(`dashboardDetailRequest != nil`)가 메인 화면을 덮고 있을 때도 `WeatherBackdrop` 애니메이션이 중단되지 않았다.
5. **메인 화면의 중첩 `GeometryReader`, 상시 오프스크린 `.mask`, 원거리 페이지 상시 마운트 (`WeatherDashboardView.swift`)**
   - `TabView`가 이중 `GeometryReader`로 감싸져 있었고, `showsCompactHeader == false`인 기본 상태에서도 모든 페이지 `ScrollView`에 `.mask { Rectangle() }`가 상시 적용되어 오프스크린 마스크 합성 패스가 유지되었다.
   - 즐겨찾기 지역이 많아져도 모든 페이지의 전체 카드 트리(`.thinMaterial` 카드 + 일별 10일 뷰 + 상세 그리드)가 동시에 유지되었다.
6. **일별 예보 온도 범위 막대의 행별 `GeometryReader` 10회 중복 (`DailyForecastCardView.swift`)**
   - 페이지당 최대 10개 행의 `TemperatureRangeBarView`가 각각 `GeometryReader` + 중첩 `ZStack`을 사용해 레이아웃 패스 비용을 증가시켰다.

---

## 2. 측정 환경 및 재현 방법

- **환경**: macOS 호스트, Xcode 27.2, iOS 27.0 Simulator (`iPhone 18 Pro`, arm64)
- **Debug vs Release 구분**: 동일한 계측 테스트(`LocationsAndDashboardViewModelTests/measureDashboardSwipePerformanceMetrics()`)를 `-configuration Debug`와 `-configuration Release`로 각각 격리 실행해 컴파일러 최적화 차이를 구분 측정했다.
- **Instruments CLI 제약**: 현재 에이전트 실행 환경에서는 `xcrun xctrace`가 시스템 임시 경로(`com.apple.dt.InstrumentsCLI`) 접근 오류로 실행되지 않아, 시뮬레이터 내 결정론적 코드 계측(메인 스레드 경과 시간 `CFAbsoluteTimeGetCurrent`, `withObservationTracking` 무효화 카운터, 위젯 리로드/위치 요청/로딩 전환 스파이)으로 전후 정량 비교를 수행했다.
- **`os_signpost` 구간 계측 추가**: 실기기 Xcode Instruments(`Time Profiler`, `SwiftUI`, `Animation Hitches`, `Points of Interest`)에서 바로 구간을 확인할 수 있도록 `WeatherAppViewModel`에 `OSSignposter(subsystem: "com.yeongdu.YeongduWeather", category: "DashboardPerformance")` 이벤트/인터벌(`SelectedPageChanged`, `RefreshSavedLocation`, `RefreshCurrentLocation`)을 추가했다.

### 재현 및 재측정 명령

```sh
# 1) Release 구성 격리 성능 측정
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather \
  -configuration Release -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -only-testing:'YeongduWeatherTests/LocationsAndDashboardViewModelTests/measureDashboardSwipePerformanceMetrics()' test

# 2) 전체 단위·회귀 테스트 (55개)
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test

# 3) 기기용 Release 통합 빌드
xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather \
  -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

---

## 3. 수정한 파일 및 변경 내용

- `YeongduWeather/Location/DomesticLocationCatalog.swift`
  - `shortDisplayName(for:)` 전용 초경량 테이블(`shortNameByID`)을 분리해 TSV의 앞 4개 행정명 컬럼만 읽고 위경도·격자·중기구역·검색 인덱스 생성을 건너뛰도록 변경.
  - `location(for:)`도 검색 인덱스 대신 경량 `catalogRecordsByID`를 참조하도록 분리.
  - 검색 인덱스(`searchableItems`) 구축 시 Swift Regex 2종을 동등한 순수 문자열 함수(`splitDistrict`, `numberedDongBase`)로 대체해 검색 시트 초기 로딩 비용도 함께 절감.
- `YeongduWeather/Data/WeatherRepository.swift`
  - 캐시 신선도를 확인하는 `needsRefresh(for:)` 추가.
- `YeongduWeather/Features/Dashboard/WeatherAppViewModel.swift`
  - 페이지별 경량 `@Observable` 박스(`PagePhaseBox`) 도입 및 내부 캐시·태스크 프로퍼티 `@ObservationIgnored` 적용으로 페이지 간 SwiftUI 관찰 무효화 완전 격리.
  - `selectedPage` 전환 시 동기 디스크 쓰기·위젯 리로드를 제거하고, 스와이프 정착 후 백그라운드(`Task.detached(priority: .utility)`)로 선택 페이지만 지연 저장(`350ms` 디바운스) + `flushPendingSelectionPersistence()` 제공.
  - 빠른 연속 스와이프 시 `180ms` 디바운스 및 이전 자동 갱신 태스크 취소(`selectionRefreshTask`).
  - 신선한 캐시가 이미 표시 중인 지역은 `.loading` 전환 없이 유지(`forceRefresh == true` 또는 표시 데이터 부재 시에만 `.loading`).
  - 최근 5분 내 정상 확인되고 캐시가 신선한 `.currentLocation` 재방문 시 불필요한 GPS/역지오코딩·디스크 쓰기·위젯 리로드 생략.
  - `OSSignposter` 성능 계측 이벤트/인터벌 추가.
- `YeongduWeather/App/YeongduWeatherApp.swift`
  - `scenePhase`가 `.inactive`/`.background`로 전환될 때 `viewModel.flushPendingSelectionPersistence()`를 호출해 마지막 선택 지역 복원 보장.
- `YeongduWeather/Features/Dashboard/WeatherDashboardView.swift`
  - 이중 `GeometryReader`를 단일 `GeometryReader`로 단순화.
  - 상단 축약 헤더가 실제로 활성화된 경우에만 `.mask`를 적용하는 `CompactHeaderMaskModifier` 도입(평상시 오프스크린 마스크 패스 제거).
  - 현재 페이지 기준 `±2` 인접 범위(최대 5페이지)는 스크롤 상태를 유지한 채 즉시 전환 가능하도록 마운트하고, 3칸 이상 떨어진 원거리 페이지는 경량 플레이스홀더로 메모리·오프스크린 재질 비용 상한 유지.
  - `ForecastDetailView` 시트 표시 중(`dashboardDetailRequest != nil`)에도 `WeatherBackdrop` 애니메이션 일시 중지.
- `YeongduWeather/DesignSystem/WeatherBackdrop.swift`
  - `WeatherAtmosphereView`의 `.id(theme.kind).transition(.opacity)`를 제거해 테마 변경 시 이중 `TimelineView`+`Canvas` 동시 실행 방지(하늘 그라디언트 크로스페이드와 시각 품질은 유지).
  - 구름 렌더링(`drawClouds`)에서 정적 단위 타원 `Path`와 프레임당 1회 생성한 방사형 그라디언트 `Shading`을 재사용.
- `YeongduWeather/Features/Dashboard/DailyForecastCardView.swift`
  - `TemperatureRangeBarView`의 `GeometryReader` + 중첩 `ZStack`을 단일 `Canvas` 렌더링으로 교체(동일한 6pt/8pt 막대·그라디언트·오늘 현재 기온 점 유지).
- `YeongduWeatherTests/LocationsAndDashboardViewModelTests.swift`
  - 지역 전환 메인 스레드 지연, 형제 페이지 관찰 무효화 팬아웃, 캐시 `.loading` 전환, 스와이프 중 위젯 리로드/위치 재요청, 지연 선택 페이지 복원 및 단축 지명 정합성을 검증하는 성능 회귀 테스트(`measureDashboardSwipePerformanceMetrics`) 추가.

---

## 4. 수정 전후 비교 (실측 결과)

> 아래 수치는 모두 iPhone 18 Pro Simulator(iOS 27.0)에서 동일 테스트(`measureDashboardSwipePerformanceMetrics`, 6개 저장 지역 + 현재 위치 간 21회 연속 전환)를 수정 전(`HEAD 2ac080b`)과 수정 후 각각 실행해 실측한 값이다. FPS나 실기기 히치율은 이 환경에서 측정하지 않았으므로 임의 추정치를 기재하지 않는다.

### Release 구성 (`-configuration Release`)

| 측정 항목 | 수정 전 (Before) | 수정 후 (After) | 변화 |
|---|---:|---:|---|
| `cold_shortDisplayName_ms` (최초 단축 지명 6건) | `5,164.135 ms` | `30.974 ms` | **166.7× 단축** (`-99.4%`) |
| `sibling_observation_invalidations` (타 페이지 관찰 무효화) | `2 / 2` | `0 / 2` | **완전 제거** |
| `sync_selectedPage_total_ms` (21회 전환 동기 총합) | `122.809 ms` | `0.334 ms` | **367.7× 단축** (`-99.7%`) |
| `sync_selectedPage_avg_ms` (전환 1회 평균 동기 시간) | `5.848 ms` | `0.016 ms` | **365.5× 단축** |
| `sync_selectedPage_max_ms` (전환 1회 최대 스파이크) | `35.369 ms` | `0.070 ms` | **505.3× 단축** |
| `swipe_loading_churn_count` (캐시 지역 `.loading` 왕복) | `21 / 21` | `0 / 21` | **완전 제거** |
| `swipe_widget_reloads` (스와이프 중 위젯 리로드 호출) | `29회` | `0회` | **완전 제거** |
| `swipe_location_requests` (신선한 현재 위치 재요청) | `3 / 3` | `0 / 3` | **완전 제거** |

### Debug 구성 (`-configuration Debug`)

| 측정 항목 | 수정 전 (Before) | 수정 후 (After) | 변화 |
|---|---:|---:|---|
| `cold_shortDisplayName_ms` (최초 단축 지명 6건) | `17,003.667 ms` | `406.070 ms` | **41.9× 단축** (`-97.6%`) |
| `sibling_observation_invalidations` (타 페이지 관찰 무효화) | `2 / 2` | `0 / 2` | **완전 제거** |
| `sync_selectedPage_total_ms` (21회 전환 동기 총합) | `29.289 ms` | `0.167 ms` | **175.4× 단축** |
| `sync_selectedPage_avg_ms` (전환 1회 평균 동기 시간) | `1.395 ms` | `0.008 ms` | **174.4× 단축** |
| `sync_selectedPage_max_ms` (전환 1회 최대 스파이크) | `2.743 ms` | `0.022 ms` | **124.7× 단축** |
| `swipe_loading_churn_count` (캐시 지역 `.loading` 왕복) | `20 / 21` | `0 / 21` | **완전 제거** |
| `swipe_widget_reloads` (스와이프 중 위젯 리로드 호출) | `29회` | `0회` | **완전 제거** |
| `swipe_location_requests` (신선한 현재 위치 재요청) | `3 / 3` | `0 / 3` | **완전 제거** |

---

## 5. 남아 있는 잠재 병목

1. **실시간 `.thinMaterial` 카드 다중 블러 + 동적 배경 `Canvas` 동시 합성 비용**
   - 디자인 품질 유지를 위해 각 카드의 시스템 `.thinMaterial`과 `WeatherBackdrop`의 구름·강수 애니메이션을 그대로 보존했다. 구형 기기나 발열 상태에서 좌우 스와이프 도중 두 페이지의 `.thinMaterial` 카드 약 20개가 애니메이션 배경 위에서 동시에 합성될 때 GPU 필레이트 부담이 남을 수 있다. 실기기 Core Animation / Animation Hitches 프로파일링에서 GPU 병목이 확인될 경우, 드래그 중 배경 `TimelineView`만 일시 정지하는 최소 보완을 검토할 수 있다.
2. **지역 검색 시트 최초 진입 시 `searchableItems` 지연 초기화**
   - 메인 화면 콜드 경로에서는 `searchableItems`를 완전히 분리했고 Regex도 제거했으나, 사용자가 지역 검색 시트에서 최초 검색어를 입력할 때 3,837행의 `searchPaths`가 1회 구축된다(`LocationsManagementView`가 비동기 태스크에서 호출하므로 UI 차단 위험은 낮으나 최초 검색 응답 지연 가능성은 잔존).
3. **`WeatherDashboardView.body`의 `selectedPage` 변경 시 `ForEach` 스캔**
   - `selectedPage`가 바뀔 때 `WeatherDashboardView.body`는 하단 페이지 캡슐과 배경 테마 갱신을 위해 1회 평가된다. 인접 페이지의 입력 프로퍼티가 동일해 불필요한 하위 `body` 재평가는 방지되나, 10개 이상 도시를 저장한 상태에서 `±2` 윈도우 경계를 넘는 순간 새 페이지 최초 마운트 비용이 발생할 수 있다.

---

## 6. 실기기에서 추가 확인이 필요한 항목 (미검증)

- **ProMotion(120Hz) 및 60Hz 실기기 Animation Hitches / Core Animation 프로파일링**: Release/Profile 빌드에서 Xcode Instruments(`Animation Hitches`, `SwiftUI`, `Time Profiler`, `Core Animation`, `Points of Interest`의 `DashboardPerformance` signpost)를 연결해 실제 손가락 스와이프·빠른 연속 전환·세로 스크롤·시간별 예보 가로 스크롤 중 히치 시간(`ms/s`)과 GPU 프레임 시간을 확인해야 한다.
- **실제 기상청 API 응답 및 CoreLocation 실기기 조건 검증**: 네트워크 지연·실제 GPS/역지오코딩 응답 중 빠른 좌우 전환 시 프레임 유지 및 5분 재사용 정책 체감 확인.
- **장시간 강수/구름 애니메이션 구동 시 발열 및 저전력 모드·동작 줄이기·투명도 줄이기 실기기 동작 확인**.
