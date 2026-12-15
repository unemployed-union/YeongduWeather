# YeongduWeather 인수인계

## 날씨 메뉴 현재 기온 굵기 (2026-12-15 KST)

- `LocationsManagementView.swift`의 `SavedLocationCardRow`에서 현재 기온의 시스템 폰트 굵기를 Thin에서 Light로 한 단계 올렸다. 시뮬레이터용 통합 빌드가 통과했으며 실제 화면은 미검증이다.
- 빌드 명령은 아래 툴바 버튼 분리 단계와 같다.

## 날씨 메뉴 툴바 버튼 분리 (2026-12-15 KST)

- `LocationsManagementView.swift`의 설정과 완료를 독립 툴바 항목으로 배치했다. iOS 26 이상에서는 고정 `ToolbarSpacer`로 두 버튼의 Liquid Glass 배경을 분리한다.
- `xcodebuild -scheme YeongduWeather -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/yd-widget-columns-build CODE_SIGN_IDENTITY=- build` 통합 빌드 성공. 실제 화면 렌더링과 버튼 터치는 미검증이다.

## 도시 추가 미리보기 로딩 배경 (2026-12-15 KST)

- `LocationsManagementView.swift`의 `LocationSearchPreviewSheet`에서 ScrollView가 로딩 표시 너비로 줄어도 배경은 시트를 채우도록 `weatherCardBackdrop` 앞에 가용 너비·높이 전체 프레임을 적용했다. 전경은 0.2초 전환하며 동작 줄이기를 따른다. 취소된 작업의 결과는 반영하지 않는다.
- 아래 도시 목록 단계의 xcodebuild test 명령으로 통합 빌드 및 75건 통과. 별도 iPhone 18 Pro 시뮬레이터용 Mock 앱에서 12초 지연 로딩, 성공, 강제 오류 스크린샷으로 전체 배경과 성공 시 예보 카드 재질을 확인했다. 지연은 테스트 앱에만 적용했다.
- 수정 전 캡처 두 번은 시트가 나타나기 전이라 사용자 이미지와 코드로 원인을 대조했다. 실기기, 실제 캐시 유무별 조회, 연속 전환·취소, 스크롤·닫기 및 전환 중 깜빡임은 추가 확인 대상이다.

## 도시 추가 미리보기 카드 배경 (2026-12-15 KST)

- `LocationsManagementView.swift`의 `LocationSearchPreviewSheet`에서 단독 하늘 배경을 ScrollView의 `weatherCardBackdrop`으로 교체했다. 시트의 날씨와 카드 앵커로 메인과 동일한 공유 블러·틴트·둥근 마스크를 그린다.
- 아래 도시 목록 단계와 동일한 xcodebuild test 명령으로 통합 빌드 및 75건 통과. 별도 시뮬레이터 앱에서 서울 Mock 낮·밤 스크린샷으로 시간별·10일 예보 배경과 둥근 모서리를 확인했다.
- 추가 확인 대상은 실기기, 메인과 동일 조건 화면 비교, 스크롤 중 2열 카드와 깜빡임, 반복 열기·닫기 및 성능이다.

## 도시 목록 카드 너비 (2026-12-15 KST)

- `YeongduWeather/Features/Locations/LocationsManagementView.swift`의 나의 위치·즐겨찾기 카드에 `cardRowInsets`를 공통 적용했다. 검색창과 정렬하도록 insetGrouped 기본 여백에 더해지던 행 좌우 16pt를 0으로 줄이고 상하 6pt와 카드 내부 16pt는 유지했다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,id=2A4F1EB4-3BF0-48C7-BA52-6528DAA73422' -derivedDataPath /tmp/yd-widget-columns-build -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 통합 빌드 및 75개 테스트 통과. 즐겨찾기 추가·삭제·재정렬 로직 포함.
- 다음 확인 대상은 화면 크기별 실제 정렬, 긴 지명, 편집·스와이프 제스처 및 스크롤 성능이다. 화면 검증은 미실시.

## 메인 미세먼지 카드 순서 (2026-12-15 KST)

- `WeatherDashboardView.swift`의 WeatherPageContentStack에서 일별 예보(2) → 미세먼지(3) → 세부 정보(4) 순으로 zIndex를 맞추고 미세먼지의 마지막 카드 예외를 제거했다. 지역 ID와 표시 조건은 유지했다. `WeatherMetricsGridView.swift`는 이전 위치를 설명하던 주석만 삭제했다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 통합 빌드와 75건 통과. 순서·중복은 코드로 확인했다. 실제 스와이프, 접힘·복원, 비활성 시 간격 및 상세 열기는 기기에서 추가 확인이 필요하다.

## 홈 위젯 일별 아이콘 여백 (2026-12-15 KST)

- `YeongduWeatherWidget/Views/HomeScreenWeatherWidgetViews.swift`의 WidgetDailyForecastRows에서 최저기온 열을 55pt 우측 정렬로 고정했다. 314pt 행에서 트랙 시작은 141pt(45%). 최고기온 공통 열과 양쪽 8pt 간격, 비율 계산은 유지한다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- -only-testing:YeongduWeatherTests/WeatherWidgetTests test` 통합 빌드 및 13건 통과. macOS SwiftUI ImageRenderer에서 예시 행(대체 아이콘) 314pt 전후 및 260pt 음수·두 자릿수 정렬을 확인했다. 시뮬레이터 별도 실행 시 XPC 연결 오류와 Simulator.app 경로 문제로 WidgetKit Preview 및 실기기 배치는 미확인.

## 10일 예보 카드 가로 정렬 (2026-12-15 KST)

- `YeongduWeather/Features/Dashboard/DailyForecastCardView.swift`의 `DailyHighTemperatureColumn`이 일반 행에서 가장 넓은 최고 기온 표기만큼 공통 열을 잡아 오른쪽에 정렬한다. 열의 상한은 기본 34pt이며 Dynamic Type에 맞춰 확장한다. 카드의 공통 16pt 패딩과 열 사이 9pt 간격을 사용하고, 남은 폭을 기존 Canvas에 넘긴다. 아래의 34pt 고정·왼쪽 정렬 기록을 대체한다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- ARCHS=arm64 test`로 Debug 앱·위젯 통합 빌드 및 테스트 75건 통과.
- 예시 데이터의 수정 전후를 렌더링해 362pt 카드의 10개 행에서 트랙과 최고 기온이 47px씩 오른쪽으로 확장·이동하고, 왼쪽 영역 픽셀은 동일함을 확인했다. 현재 기온 점은 계산한 좌표와 1px 이내로 일치했다. 288pt 카드에서 음수·두 자릿수·결측과 큰 글자를 비교했다. 접근성 크기 3의 좁은 폭에서 기존 날짜 생략은 변경 전후 동일하다.
- 임시 예시 데이터 앱의 `DailyCardUITest.testScrollAndOpenDailyForecast`에서 대시보드 스크롤, 다음 날 상세 화면 열기와 닫기 통과.
- 실기기 및 실시간 기상청 응답 검증은 이번 범위에 포함하지 않았다.

## README 스크린샷 (2026-12-15 KST)

- `README.md`에 앱 소개, 실행 방법, 대시보드·기온 상세 및 홈·잠금 화면 위젯을 추가했다. 이미지 네 장은 `docs/screenshots/`에 있다. 문서와 이미지 변경만 포함한다.
- `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,id=2A4F1EB4-3BF0-48C7-BA52-6528DAA73422' CODE_SIGN_IDENTITY=- build`로 원본 앱·위젯 통합 빌드 성공. iPhone 18 Pro (iOS 27.0)의 임시 캡처 빌드에서 기존 앱·위젯 SwiftUI 뷰를 예시 데이터로 렌더링하고 `xcrun simctl io booted screenshot`으로 캡처했다.
- 후속 확인 범위는 실기기 홈·잠금 화면에서 WidgetKit 배치와 갱신 확인이다. 실시간 API와 실기기는 이번 문서 작업에서 검증 범위에 포함하지 않았다.

## 메인 카드 배경 합성 (2026-12-14 KST)

- 아래 기존 재질 기록을 대체한다. `WeatherDashboardView.swift`에서 `WeatherCardAndBackdrop.swift`의 weatherCardBackdrop을 적용한다. 일반 모드에서는 동일한 날씨 하늘을 한 겹 더 그려 14pt 블러와 흰색 5%를 한 번 적용하고 접힘 도형·불투명도로 마스킹한다. 제목 72%. 대비 증가와 투명도 줄이기는 기존 분기 유지. 불투명 블러 실험은 시뮬레이터에서 어두운 띠가 생겨 제외했다.
- 아래 위젯 단계의 Debug test 75건 통과, 기존 재질 단계의 Release build 성공. 별도 Mock 시뮬레이터 GlassTests.testCards에서 낮·밤, 구름, 비, 2열 겹침과 지역 전환 확인. 동일 위치 카드 안쪽 HSV 채도는 낮 44→62%, 밤 33→58%. 다음 확인 대상은 실기기에서 추가 하늘 렌더링과 스크롤 마스크의 GPU 비용 및 빠른 드래그 동기화다.

## 홈 위젯 일별 기온 정렬 (2026-12-14 KST)

- `YeongduWeatherWidget/Views/HomeScreenWeatherWidgetViews.swift`의 `WidgetDailyForecastRows`에서 최저·최고 열 각각의 너비를 해당 열의 표시 문자열 중 가장 넓은 값으로 정한다. 두 열을 trailing에 맞추고 나머지 너비를 공통 트랙에 할당한다. 기존 8pt 간격과 `WidgetCompactTemperatureBar`의 구간 계산 및 스타일을 유지했다. Large 레이아웃을 쓰는 홈 화면 경로에 적용된다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,id=2A4F1EB4-3BF0-48C7-BA52-6528DAA73422' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- -only-testing:YeongduWeatherTests/WeatherWidgetTests test`로 앱·위젯 통합 빌드와 관련 테스트 13건 통과.
- 실제 Large SwiftUI 뷰를 별도 시뮬레이터 앱에서 같은 Mock 값으로 비교했다. 5개 행의 트랙이 모두 456→485px로 늘었고, 최고 기온 끝이 첨부 Apple 날씨 예시처럼 구분선과 같은 정렬 기준에 놓였다. `2°`, `12°`, `-2°`, `-12°`, `0°`에서 잘림·겹침이 없었으며 색 구간의 시작과 길이가 기존 계산과 1px 이내로 일치했다.
- 후속 확인 범위는 Xcode Widget Preview와 실기기 홈 화면이다. 명령줄에서 WidgetKit 확장을 직접 표시할 수 없었으며 연결된 iPhone의 개발자 모드는 꺼져 있었다.

## 메인 날씨 카드 재질 (2026-12-14 KST)

- `WeatherDashboardView.swift`의 날씨별 고정 틴트와 재질 분기를 제거했다. `WeatherCardAndBackdrop.swift`의 `WeatherCardSurface`는 외곽선 없이 기존 접힘 도형 안에 ultraThinMaterial과 흰색 5.5%를 적용한다. 대비 증가 시 regularMaterial, 투명도 줄이기 시 시스템 보조 배경을 사용한다. 제목과 본문은 같은 표면에서 함께 사라진다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 75건 통과. `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` 성공. 화면 비교와 실기기 후속 측정 범위는 PERFORMANCE.md 참조.

## 날짜별 상세 화면 좌우 스와이프 성능 병목 최적화 (2026-12-13 KST)

- **원인 분석**: Release 시뮬레이터 계측과 `Time Profiler` 결과, 드래그·정착 시 프레임 저하의 주원인은 (1) `ForecastPresentedOffset: Animatable` + `.offset(x:)` 및 `CGDrawingLayer`의 가시 영역 크롭 재래스터화(`CABackingStoreUpdate_` 889샘플, `CGDrawingLayer.draw` 613샘플, `_UIHostingView.layoutSubviews` 1,218샘플), (2) 비지연 `VStack` 기반 3페이지 × 5~7개 차트 동기 일괄 생성, (3) `selectedDay` 변경 시 `ForecastDetailView.body` 전체 및 `supports()`·`apparentTemperatureSpan`·`collectedProvenances` 중복 계산, (4) 3페이지 고정 윈도우로 인한 왕복 재구성이었다.
- **주요 변경**:
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailView.swift`: SwiftUI `Animatable` 오프셋 페이저를 UIKit `ForecastPagingViewController`(`stageView` `CALayer.transform` 직접 이동 + `UIPanGestureRecognizer` + `UIViewPropertyAnimator`, 최대 5페이지 LRU `UIHostingController` 풀, 정착 후 유휴 이웃 프리워밍)로 교체했다. `ForecastPagerState`로 `selectedDay` 관찰을 `ForecastDateHeader`로 격리하고, 페이지 본문을 `LazyVStack`과 지연 확장 `ForecastSupplementalDisclosure`로 전환했다. `OSSignposter(category: "ForecastDetailPerformance")`를 추가했다.
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailChart.swift`: 정적 벡터 `Chart` 계층에만 원본 Retina 해상도 `.drawingGroup()`을 적용하고 `conditionIcons`·`ForecastDetailSelectionGuide`·`ForecastHorizontalPan`·`SpatialTapGesture`를 바깥 `.overlay`로 분리했으며 `ForecastPlotFrames` `PreferenceKey`를 제거했다.
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailData.swift`: `ForecastDetailChartModel`, `ForecastDetailPageModel`, `ForecastDetailCache`(날짜·지표별 불변 모델 캐시 및 오늘 과거 자료 선택적 무효화)를 추가했다.
  - `YeongduWeatherTests/WeatherNormalizationAndMergeTests.swift`: `forecastDetailCacheReuseAndSelectiveInvalidation` 단위 테스트 추가.
- **검증 결과**:
  - Release 시뮬레이터 계측(`PERFORMANCE.md` 상세): 20회 연속 왕복 드래그 평균 `25.44ms → 0.31ms`(최대 `54.77ms → 1.28ms`), 정착 18.5ms 초과 히치 `94회 → 0회`(최대 `153.39ms → 16.67ms`), 메모리 `72.72MB → 45.39MB`, `Time Profiler` 활성 CPU 표본 `3,657 → 709`(-80.6%), `CGDrawingLayer.draw` `613 → 9`(-98.5%).
  - 전체 단위 테스트 75건(8개 스위트) 통과, 기기용 무서명 Release 통합 빌드 성공.
- **미검증 항목**: 연결된 실기기(`송영우의 iPhone`) 오프라인 상태로 실기기 60/120Hz ProMotion Animation Hitches, 실제 손가락 드래그·세로 스크롤·모달 당겨 닫기 체감 및 실시간 API 갱신 중 전환은 실기기 확인이 필요하다.

## 오늘 복귀 시 차트 이동 및 중복 생성 수정 (2026-12-13 KST)

- `ForecastDetailView.swift`에서 오늘 과거 자료 작업의 수명을 최초 오늘 진입부터 시트 종료까지로 변경했다. 진행 표시는 출처 아래에 두고 페이지 입력에서 분리했다. 오늘 자료 변경 시 오늘과 공통 체감온도 범위에 필요한 페이지만 갱신한다. 기존 날짜 ID, 제스처와 정착 처리를 유지한다.
- `ForecastDetailData.swift`의 `ForecastDaySwipe.pages`가 양 끝에서도 최대 세 날짜를 재사용한다. `WeatherNormalizationAndMergeTests.swift`에서 날짜 누락·양 끝·직접 이동을 검사한다. 아래 세로 스크롤 단계의 xcodebuild 명령으로 단위 74건 통과, 무서명 Release 빌드 성공. 녹화와 호출 수 비교는 `PERFORMANCE.md`에 기록했다.
- 임시 Mock 시뮬레이터에서 오늘 복귀 시 카드 상단의 55pt 이동이 재현되지 않았다. 내일 표시 중 지연된 관측 13건이 도착한 경우도 확인했다. 시간 선택선 유무에 따라 접근성 프레임 상단이 4pt 달라져 왕복 비교는 양쪽 모두 선택을 해제한 상태로 수행한다.
- 두 왕복 경로(오늘↔내일, 모레까지 왕복) 각 10회에서 날짜와 복귀 위치를 확인했다. 이어진 경계 검사는 마지막 날을 12/5로 가정해 실패했다. 활성 날짜 목록(11/26~12/6)과 정착 후 선택 확정을 기준으로 별도 경계 검사 통과. 그래프 선택, 세로 스크롤·시트 닫기, 온도 전환, 동작 줄이기 분기도 통과했다. 정착 중 반전은 테스트 코드로 주입했다.
- 후속 확인은 개발자 모드를 켠 실기기의 빠른 재터치·방향 반전, 60/120Hz 프레임 비용과 실제 관측 응답 타이밍이다.

## 날짜 드래그 종료 후 정착 복구 (2026-12-13 KST)

- `ForecastDetailView.swift`에서 정착 직전 목적지를 날짜 헤더에 먼저 반영하면 이동 완료 콜백이 3~9ms 만에 실행됐다. 헤더가 확정일만 읽도록 바꾼 대조 실험에서 동일한 양방향 정착이 복구됐다. ForecastPageMotion의 idle·dragging·settling은 관찰에서 제외한다. 이동량만 애니메이션하고 완료 시 세대 번호를 검사한 뒤 날짜 강조와 위치를 한 번에 확정한다.
- 아래 세로 스크롤 단계의 xcodebuild 명령으로 단위 73건, 무서명 Release 빌드 및 임시 Mock 시뮬레이터 UI 6건 통과. `xcrun simctl io … recordVideo` 녹화와 표시 위치 로그에서 80pt 취소, 180pt 다음·이전, 85pt 빠른 이동의 중간 프레임 확인. 각각 종료부터 완료까지 약 203·250·263·246ms였다.
- 별도 testReverse에서 −363.56pt 지점에 반대 드래그 130pt를 코드로 주입해 재기준 위치 168.44pt와 원래 날짜 복귀를 확인했다. 오늘 복귀 직후 기존 과거 자료 로딩 표시로 차트가 잠깐 아래로 이동했다. 로딩 UI는 유지했다. 실기기에서 정착 직전 재터치와 ProMotion 체감은 후속 확인 대상이다.

## 날짜별 상세 페이지 재사용 (2026-12-13 KST)

- `ForecastDetailView.swift`의 ForecastDayPager에서 선택일과 양옆 날짜를 같은 ForEach 안에 유지한다. ForecastPageContent가 날짜별 차트와 축을 재사용한다. 드래그와 정착 후 위치 초기화에는 애니메이션을 차단하고 기존 방향 인식과 속도 기반 정착을 유지했다. `ForecastDetailChart.swift`에서 공유 선택 시각이 다른 날짜의 막대에 붙지 않도록 제한했다.
- 아래 세로 스크롤 단계와 같은 xcodebuild 명령으로 단위 73건, 별도 임시 Mock 시뮬레이터 UI 5건 통과, 무서명 Release 빌드 성공. 50pt를 왼쪽으로 끌어 정지할 때 표시 offset과 종료 입력 모두 −50pt였다. 캡처에서 고정 헤더와 이웃 페이지를 확인했고 취소 후 11/26→12/1 연속 이동 및 기존 세로·시트·차트 제스처도 통과했다.
- `PERFORMANCE.md`에 생성 횟수 비교를 기록했다. 빠른 180pt 드래그의 마지막 종료 전 표시 표본은 168.7~177.7pt였다. 실제 손가락과 프레임별 오차, 정착 중 반대 입력, 실기기 프레임 비용은 개발자 모드 활성화 후 확인할 항목이다.

## 상세 화면 세로 스크롤과 시트 닫기 복구

2026-12-13 (KST). 기존 날짜·그래프 DragGesture가 인식 후 방향을 검사해 세로 입력까지 선점했다. 수정 전 Mock 시뮬레이터에서 본문과 그래프를 위로 밀어도 차트 Y가 404.67pt에 머물고 최상단 본문 당겨 닫기도 실패했다.

- `ForecastDetailView.swift`의 ForecastHorizontalPan과 `ForecastDetailChart.swift`의 날짜별 플롯에서 시작 위치를 구분한다. 가로 이동이 세로의 1.6배를 초과할 때만 인식을 시작한다. 빠른 입력도 최초 터치점 기준으로 판별한다. 일반 가로 입력은 기존 실시간 페이징과 속도 기반 정착에, 그래프는 시간 선택에 연결했다. 세로 입력은 기존 ScrollView와 네이티브 sheet가 처리한다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,id=2A4F1EB4-3BF0-48C7-BA52-6528DAA73422' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test`로 단위 테스트 73건 통과. 별도 임시 Mock 프로젝트에서 같은 명령으로 UI 4건 통과. 본문·그래프 스크롤, 당겨 닫기·취소·재진입, 헤더·핸들, 날짜 목록·양방향 전환, 그래프 선택, 온도 전환과 습도 화면 확인.
- `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` 성공. 후속 확인 대상은 실기기와 iOS 17에서 정착 도중 재입력, 빠른 방향 반전 및 프레임 성능이다.

## 날짜 스와이프 정착과 연속 입력

2026-12-12 (KST). `ForecastDetailView.swift`의 ForecastDayPager에서 고정 easeOut과 정착 중 입력 차단을 제거했다. 플롯 제스처와 한 개의 세로 ScrollView를 유지하기 위해 기존 DragGesture를 사용한다. 양쪽 각 한 페이지를 기존 자료로 준비하고, 날짜 버튼으로 건너뛸 때는 해당 방향의 미리보기만 교체한다. 이동 중에는 ForecastPageOffset만 연속 이동량을 관찰한다. 재입력 시 화면상의 위치에서 이어가고 세대 번호로 이전 완료 처리를 무효화한다.

- `ForecastDetailData.swift`의 ForecastDaySwipe에서 가장자리 저항과 잔여 거리·진행 속도 기반 0.10~0.32초 정착 곡선을 계산한다. 시간축이 선형인 3차 베지어의 첫 제어점을 제한해 목표를 넘지 않게 한다. `WeatherNormalizationAndMergeTests.swift`에 대칭 저항·거리·속도·기울기 검증을 추가했다.
- 아래 날짜 전환 단계의 xcodebuild 명령으로 73개 테스트 통과, 무서명 Release 빌드 성공. 별도 Mock 시뮬레이터 XCTest 2건 통과. 짧은 드래그 후 정지·취소, 첫날 바깥 방향, 빠른 이동, 양방향 이동과 날짜 건너뛰기, 차트 드래그·온도 유지·세로 스크롤·닫기를 확인했다. 전환 직후 상단 강조가 뒤늦게 갱신되던 문제는 ForecastDateHeader가 손을 놓아 확정한 목적지를 읽도록 수정했고 캡처에서 27일 일치를 확인했다.
- 실기기 개발자 모드가 꺼져 있어 ProMotion·프레임 비용·메모리 측정은 미검증. 전환 중 재입력과 방향 반전, 마지막 날짜 경계, 중기 전환, 동작 줄이기의 실제 체감은 후속 확인 대상이다.

## 상세 온도 카드 통합

2026-12-12 (KST). `ForecastDetailView.swift`의 `detailContent`가 온도 종류와 무관하게 카드 밖에 도시·날짜를 표시한다. `metricSection`은 배경·Picker를 유지하고 체감 요약(`summaryContent`)과 범위 막대를 한 카드에 배치한다. 중기 일별 범위와 0.3초 전환 유지.

- 아래 단계와 같은 xcodebuild 명령으로 72개 통과(부분 자료·중기 미지원 포함), Release 무서명 빌드 성공. 별도 Mock 시뮬레이터 UI 테스트 2건 통과. 서울 11월 27일 캡처에서 양 모드의 도시·날짜와 카드 상단 위치 일치, 체감 카드 통합 및 반복 전환 후 배치 확인. 날짜 버튼·스와이프·차트 선택 확인. 실기기에서 빠른 전환 중 프레임 변화와 중기 화면 시각 검증은 남아 있다.

## 날짜별 상세 화면 스와이프와 온도 전환

2026-12-12 (KST). `ForecastDetailView.swift`의 ForecastDayPager는 고정 날짜 목록 아래의 세로 ScrollView를 유지한다. 버튼과 스와이프는 같은 finish 경로로 날짜를 확정하고 기존 차트 선택을 해제한다. `ForecastDetailChart.swift`에서 기존 플롯 좌표를 전달해 차트에서 시작한 드래그를 제외한다. `ForecastDetailData.swift`의 ForecastDaySwipe는 방향과 거리·예상 이동량을 판정한다.

- 온도 선택은 날짜와 독립적이다. 카드 배경과 Picker를 유지하고 내부 제목·그래프·범위를 0.3초 동안 교차 페이드하며 높이를 조정한다. 동작 줄이기에서는 수평 이동과 높이 애니메이션을 생략한다.
- `WeatherNormalizationAndMergeTests.swift`에 이동 경계·비활성 날짜 건너뛰기·방향 반전·임계값 검증 추가. `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,id=2A4F1EB4-3BF0-48C7-BA52-6528DAA73422' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 72개 통과. `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` 성공.
- 별도 Mock 번들에서 시뮬레이터 XCTest 2건 통과. 페이지 이동 중 선택 표시를 검사하던 테스트는 전환 완료 후 검사하도록 조정했다. 좌우 이동·날짜 버튼·플롯 드래그·체감 선택 유지·실제 온도 복귀·세로 스크롤·닫기·12/24시간제 확인. 실기기 개발자 모드 비활성으로 녹화와 성능 계측은 미검증. 후속 검증은 동작 줄이기·VoiceOver, 빠른 연속 입력, 중기예보 경계와 깊이 스크롤한 상태에서의 높이 변화다.

## 상세 기상 차트 선택과 관측·예보 연결

2026-12-12 (KST). `ForecastDetailSeries`가 관측과 예보를 별도 시리즈로 나눠 인접한 표본 사이의 선과 영역이 끊겼다. 이제 최대 1시간 간격의 표본을 연결하고, 현재 시각이 그 사이에 있으면 렌더링 좌표 하나를 공유해 점선 영역을 실선 영역으로 넘긴다. `LineMark`와 `AreaMark`는 동일한 선형 경로를 사용하고, 선의 끝과 연결부는 둥글게 처리한다. 결측 구간은 연결하지 않는다.

- `ForecastDetailChart.swift`는 평상시 시간별 원과 마름모를 걷어내고 기온의 최고·최저, 고립 표본의 짧은 표시, 선택된 흰색 표식을 그린다. 과거 스타일은 시각으로 구분하고 관측·예보의 출처는 선택 시 표시한다. 강수량·신적설은 시간대별 막대로 유지한다.
- `ForecastDetailView.swift`는 선택 요약을 해당 차트 위에 표시한다. 선택한 시각과 아이콘, 값과 출처가 기존 요약 자리를 사용한다. 드래그가 끝나도 선택을 읽을 수 있으며, 같은 지점 재터치·결측 구간 터치·날짜 변경·VoiceOver의 선택 해제로 기본 요약을 복원한다. `ForecastDetailData.swift`의 분 단위 추정값은 인접 표본에만 적용하고 날씨 아이콘의 기준 시각을 표시한다. API와 캐시, 시간제 포맷과 체감온도·중기예보의 범위 표시는 기존 경로를 사용한다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 71개 통과. `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`로 앱과 위젯 통합 빌드 성공. 경계 좌표·결측·추정값 검증은 WeatherNormalizationAndMergeTests.swift와 WeatherRepositoryAndCacheTests.swift에 반영했다.
- 임시 Mock 시뮬레이터 XCTest 2건 통과. 한국어 12/24시간제 자정, 관측에서 14:34 추정값까지 드래그, 23시 예보, 재터치 해제, 날짜·체감온도 전환을 확인했다. 선택선으로 접근성 프레임 상단이 4pt 달라져 캡처의 격자선과 프레임 하단을 비교했고 그래프 위치는 동일했다. 실기기는 개발자 모드가 꺼져 있어 실제 API 화면과 스크롤·드래그 성능 계측은 후속 확인이 필요하다.

## 오늘 상세 기상의 지난 시간 복원

2026-12-12 (KST). 기존 스냅샷에는 최신 초단기실황 한 건과 최신 예보 회차만 남았다. 상세 화면은 스냅샷의 시간별 자료를 읽었으므로 늦게 첫 실행하면 이미 지나간 시각의 원본 자체가 없었다.

- `WeatherRepository`와 `KMAWeatherGatewayEngine`은 상세 화면이 오늘 수치 지표를 열 때만 KST 00시부터 최신 조회 가능 회차까지 빠진 실황을 조회한다. 보관된 초단기·단기예보를 재사용하고, 과거 하늘 상태·강수확률이 비면 전날 23시 단기예보와 필요 시 직전 회차를 확인한다. 기존 단기예보 활용 승인을 사용한다. `WeatherSnapshotStore`는 격자별 당일 기록을 기존 스냅샷 파일과 별도로 저장한다.
- `ForecastDetailData`, `ForecastDetailView`, `ForecastDetailChart`는 시각·항목별 관측을 우선하며 발표가 앞선 예보와 실제 결측을 구분한다. 하늘 아이콘은 해당 시각의 예보 또는 관측된 강수 형태에 근거하고, 뷰에는 실제 관측 시각과 예보 유효 시각을 표시한다. 체감온도에는 기존 산출 방식과 최저·최고 범위를 사용한다. `WeatherDashboardView`, `WeatherAppViewModel`, `LocationsManagementView`는 기존 상세 진입 요청에 선택 격자와 기준 시각을 연결한다.
- 14:54 첫 진입 픽스처에서 일반 스냅샷의 실황은 14시 1회였다. 상세 화면은 추가로 00~13시 실황 14회와 전날 23시 단기예보 1회를 조회했다. 같은 격자·날짜의 동시 요청과 즉시 재진입에서는 추가 전송이 없었다. 앱 실행·지역 전환·백그라운드·위젯에 추가 과거 조회가 없다. 네트워크·API 인증·호출량 제한, 정시 및 자정 경계, 재실행 캐시와 결측 예보 복원을 포함해 아래 명령으로 71개 테스트를 통과했다.
  - `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test`
  - `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`로 앱·위젯 통합 빌드 성공.
- iPhone 18 Pro의 별도 모의 응답 빌드에서 한국어 24시간제 상세 차트의 00시 관측, 08시 과거 예보 드래그, 23시 예보 선택을 검증했다. 캡처에서 관측 마름모, 과거 예보 스타일, 시간별 아이콘, 양끝 마커와 현재 시각선을 확인했다.
- API허브의 동네예보 안내는 `base_date` 기준 실황 최근 1일, 초단기·단기예보 최근 3일을 명시한다. 공공데이터포털 명세는 각 요청의 발표일·시각을 지정한다. 앱이 쓰는 공공데이터포털 경로의 실제 과거 회차 보존 범위는 인증 응답으로 확인할 항목이다. 서울 등 여러 격자의 실응답과 실기기 성능 계측은 미검증이다. 연결된 iPhone은 개발자 모드가 꺼져 있었다. [동네예보 데이터 활용안내](https://data.kma.go.kr/community/nuriLovePopup.do) · [공공데이터포털 단기예보 조회서비스](https://www.data.go.kr/data/15084084/openapi.do)
- 실조회에서 당일 자료가 부족할 때 ASOS 기간 조회(최대 31일)와 AWS 시간통계 정시 조회를 검토할 수 있다. 지점 관측 자료이며 관측소 매핑과 별도 API허브 키·활용 신청이 필요하다. 일반회원 공개 한도는 하루 20,000건·5GB이고 변동될 수 있다. 제품별 당일 배포 지연과 격자와의 대표성은 후속 검증 대상이다. [ASOS 시간자료](https://apihub.kma.go.kr/apiList.do?apiSeq=2) · [AWS 시간통계](https://apihub.kma.go.kr/apiList.do?seqApi=2&seqApiSub=239) · [API허브 이용안내](https://apihub.kma.go.kr/apiInfo.do)

## iPhone 시스템 시간제 적용

2026-12-12 (KST). `WeatherPresentationFormatter.swift`의 공유 포맷터는 현재 로캘의 Foundation `j`(시) 및 `jm`(시·분) 템플릿과 Asia/Seoul을 사용한다. 한국어 24시간제의 시는 00~23 두 자리로 표시한다. 시간별 예보의 ‘지금’ 조건과 API 요청·응답, 캐시, 날짜 경계는 기존 정책을 따른다.

- `ForecastDetailChart.swift`의 눈금은 시 단위이며, 선택 시각과 `AirQualityView.swift`의 관측 시간은 분까지 표시한다. 설정 및 기존 시간 문자열을 쓰는 위젯도 공유 포맷터를 사용한다. 일출·일몰은 현재 사용 중인 데이터 원본에서 시각을 제공하지 않아 기존 데이터 없음 상태를 사용한다.
- 포맷터는 로캘 변경 알림과 `YeongduWeatherApp.swift`의 활성화 시점에 갱신한다. 표시 형식이 변경되면 참조하는 뷰를 갱신하며, 시간제 변경이 추가 API 호출이나 타임라인 재예약을 시작하지 않는다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 69개 통과. 한국어·영어의 12/24시간제, 자정·정오의 KST 표기와 ‘지금’을 테스트했다. `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`로 앱·위젯 통합 빌드를 확인했다.

- iPhone 18 Pro 시뮬레이터의 고정 날씨 빌드를 한국어 h12/h23 로캘로 각각 실행했다. 메인 시간별 예보, 차트 눈금, 선택 시각과 두 모드의 레이아웃을 확인했다. 시뮬레이터 일반 설정에서 날짜 및 시간 메뉴를 열지 못해 실제 시스템 스위치 전환 후 열린 앱으로 복귀하는 시나리오와 실기기는 미검증이다.

## 날짜별 상세 차트의 오른쪽 경계

2026-12-12 (KST). 기존 차트의 오른쪽 빈 구간은 23시 마지막 예보와 다음 날 00시 축 경계 사이의 1시간이었다. `ForecastDetailData.swift`의 `chartTimeDomain`은 기본 범위를 KST 00~23시로 잡고, 같은 날짜의 23시 이후 표본이나 현재 시각이 있으면 실제 시각까지 확장한다. 다음 날 자료는 기존 일별 필터에서 제외한다.

- `ForecastDetailChart.swift`의 공통 차트는 모든 표식에 같은 시간축을 사용한다. 양끝 마커에 5pt씩 확보하며 가장자리 터치는 경계 시각을 선택한다. 기존 일별 기준으로 계산한 결측 음영을 표시 범위에서 잘라 23시 결측을 보존한다. 최근 24시간 미세먼지 차트에는 날짜별 범위를 적용하지 않는다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 68개 통과. `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` 성공. 회귀 테스트에 연말 날짜 경계, 23시 결측, 23:59 관측·현재 시각, 00시·23시 선택을 포함했다.

- 시뮬레이터의 고정 날씨 UI 테스트에서 날짜 변경, 드래그, 양끝 선택을 확인했다. 캡처에서 00시 관측 마름모와 23시 예보 마커가 모두 표시되고, 선과 채우기가 오른쪽 마지막 표본에서 끝나는 것을 확인했다. 실기기와 실시간 기상청 응답은 미검증이다.

## 상세 차트 축과 앱의 다크 모드

2026-12-12 (KST). `ForecastDetailData.swift`의 `ForecastDetailAxis`는 유효 표본의 최소·최대와 최소 4도 표시 폭으로 온도축을 계산한다. 양쪽 여유와 1·2·5·10 계열 눈금을 적용한다. 예를 들어 −1~6°C는 −2~8°C로 표시한다. 백분율은 0~100%, 강수량·풍속 등은 0 이상, PM10·PM2.5는 기존 24시간 관측 및 농도 정책을 사용한다.

- 이 단계에서 `ForecastDetailChart.swift`의 X축 내부 여백과 점을 자르던 플롯 클립을 제거했다. 날씨 아이콘은 차트의 좌표를 사용하며, `AirQualityView.swift`의 농도 차트에도 내부 가로 패딩 정리를 적용했다.
- `ForecastDetailView.swift`는 날짜와 단위 설정이 바뀔 때 축을 준비한다. 시각 선택은 상세 요약과 차트에서 관찰한다. 체감온도와 시간별 자료가 없는 중기예보는 기존 범위 표시를 사용한다.
- `YeongduWeather/Info.plist`의 `UIUserInterfaceStyle=Dark`를 앱 전체에 적용한다. 위젯은 별도 plist를 쓰므로 시스템 렌더링 정책을 따른다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 67개 통과. `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` 성공. Debug·Release 산출물의 앱 plist에서 `Dark`를 확인했고, 내장 위젯의 plist에는 해당 키가 없다.
- iPhone 18 Pro의 별도 고정 날씨 빌드에서 UI 테스트 2건을 통과했다. 상세 날짜 전환, 차트 드래그, 검색 키보드, 설정과 인증키 화면을 확인했다. 시뮬레이터에서 같은 야간 앱을 실행한 채 시스템 라이트→다크로 바꿔 색상과 야간 배경이 유지되는 것을 확인했다. 실기기와 홈·잠금화면 위젯의 시각 검증은 후속 범위다.

## 접힌 카드의 가림 전환

2026-12-12 (KST). 접힌 카드는 다음 카드가 접근하는 동안 같은 높이와 위치에 머무른다. 시간별·일별 예보, 2열 및 단독 정보 행, 중기 기상전망에 같은 전환을 적용한다.

- `WeatherTheme.swift`의 `WeatherCardFold`는 카드 하단과 기존 카드 간격으로 바로 다음 행의 상단을 구한다. 이 상단이 고정된 제목 영역을 덮는 비율에 따라 남은 비율의 제곱을 카드 전체의 불투명도로 적용한다. 겹침이 시작되면 뒤쪽 카드의 터치와 접근성 노출을 해제한다.
- `WeatherCardAndBackdrop.swift`는 기존 표면과 제목을 시각적으로만 고정한다. 같은 행의 가장 높은 제목을 공통 높이로 사용한다. `WeatherDashboardView.swift`와 `WeatherMetricsGridView.swift`는 뒤에 배치된 카드·행을 앞에 렌더링한다. 지역 정보는 스크롤의 기존 상단 오버레이에서 그린다. 출처 푸터 앞 카드와 마지막 카드는 자신의 끝에 맞춰 사라진다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test`에서 65개를 통과했다. `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`로 앱·위젯 통합 빌드를 확인했다.
- 고정 날씨를 사용한 iPhone 18 Pro 시뮬레이터 UI 시나리오 3건에서 시간별→일별, 일별→2열, 2열→2열, 단독→전체 너비, 중간 스크롤 위치, 역방향, 빠른 스와이프, 지역 전환과 상세 진입을 확인했다. 연결된 iPhone은 개발자 모드가 꺼져 있었다. 실기기 녹화, ProMotion 프레임 계측 및 시스템의 동작 줄이기·VoiceOver 확인은 후속 범위다.

## 메인 화면 카드 접힘

2026-12-12 (KST). 스크롤 상단의 직사각형 클립과 고정 제목의 별도 색 띠를 제거했다. 시간별·일별 예보, 미세먼지, 중기 기상전망 및 하단 정보 카드에 같은 접힘 방식을 적용했다.

- `WeatherCardAndBackdrop.swift`의 공통 카드에서 제목, 본문, 표면을 스크롤 배치와 분리했다. 접히는 높이로 소재·틴트·테두리의 둥근 경로를 만들고, 겹치는 본문은 제목 아래에서 잘라낸다. `WeatherTheme.swift`의 `WeatherCardFold`가 반대 방향 복원과 카드 끝에서의 제목 퇴장 위치를 계산한다.
- `WeatherDashboardView.swift`는 기존 축소 헤더에서 카드 고정선을 전달한다. `WeatherMetricsGridView.swift`는 한 행에서 접힘 위치를 공유하고 좌우의 두 표면을 따로 그린다. `AirQualityView.swift`에서는 카드의 공통 터치 영역을 사용한다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test`에서 카드 접힘 기하 테스트를 포함해 총 64개가 통과했다. `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`에서 앱과 위젯을 포함한 기기용 빌드가 성공했다.
- 별도 번들의 고정 데이터 UI 테스트 4건에서 낮·밤 접힘, 빠른 방향 전환, 상세 진입·복귀, 좌우 지역 전환, 접근성 큰 글자를 확인했다. 실기기에서 동작 줄이기, VoiceOver, 실제 데이터 새로고침 중 스크롤과 ProMotion 성능 계측을 이어서 확인한다. [PERFORMANCE.md](PERFORMANCE.md)

## 세로 스크롤 헤더 및 예보 카드 제목

2026-12-02 (KST) 구현·검증, 2026-12-11 (KST) 커밋 정리. `WeatherDashboardView.swift`와 `WeatherHeroHeaderView.swift`에서 위치별 스크롤 진행도로 지역명의 위치·크기와 큰 기온·최고/최저의 투명도를 전환한다. 고정 헤더는 현재 기온과 날씨 상태를 한 줄에 표시하고, 확장·축소 중 한 경로만 접근성 상세 진입 버튼으로 노출한다. 동작 줄이기는 추가 확대·축소를 줄인다.

- `WeatherCardAndBackdrop.swift`의 공통 카드에 제목 고정을 추가했다. 메인 시간별·일별 예보에만 적용하며, 제목은 자기 카드의 끝에서 밀려난다. 스크롤 윗부분을 직사각형으로 잘라 기존 날씨 배경을 보여준다.
- 인접 지역의 뷰는 기존 창에서 스크롤을 유지한다. 창 밖으로 나간 페이지는 다시 배치될 때 헤더를 현재 스크롤 위치에서 계산한다.
- 전후 Release 시뮬레이터 모델 측정과 실기기 미검증 범위는 [PERFORMANCE.md](PERFORMANCE.md)에 기록했다.
- iPhone 18 Pro 시뮬레이터에서 Debug 회귀 테스트 63개와 별도 고정 날씨 UI 테스트 1건을 통과했다. UI에서 세로 축소와 역방향 복원, 예보 제목 고정, 시간별 가로 스크롤, 서울·부산 왕복과 상세 화면 복귀를 확인했다. 당시 XCTest 결과는 임시 경로 `/tmp/yeongdu-scroll-ui.xcresult`에 생성됐으며 현재 환경에서는 해당 번들을 찾을 수 없다.
- `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test`와 `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`를 실행했다. 후속 검증 범위는 실제 데이터 새로고침 중 스크롤, VoiceOver·접근성 큰 글자, 60/120Hz iPhone에서의 SwiftUI 및 애니메이션 히치 계측이다.

## 에어코리아 미세먼지·초미세먼지

2026-12-02 (KST). 설정에서 켜는 선택 기능이다. 공공데이터포털에서 에어코리아 대기오염정보 및 측정소정보에 각각 활용 신청한다. 앱의 **설정 → 데이터 및 캐시 → 에어코리아**에서 기존 일반 키 재사용 또는 별도 키를 선택하고 두 서비스 연결을 확인한다. 별도 키는 두 서비스가 승인된 경우 독립 Keychain 항목에 저장한다.

- `AirKoreaProvider.swift`는 2026-06-30 기술문서에 따라 측정소 WGS84 1.1 버전, 실시간 관측 1.4 버전, 일별·PM2.5 주간 예보를 연동한다. 좌표 거리가 20km 이하인 후보에서 도시대기와 PM10·PM2.5 지원을 우선하고 점검·결측 시 최대 3개 후보를 순서대로 확인한다.
- `AirKoreaRepository.swift`는 기존 원자적 JSON 저장을 재사용한다. 관측 1시간, 일별 예보 3시간, 주간 6시간, 측정소 목록 7일의 독립 캐시와 메모리 지점 매핑을 유지한다. 앱 선택 페이지의 350ms 안정화 후 관측을 갱신하고, 기존 백그라운드 작업 기회에는 선택 지역 1곳만 시도한다. 90분 이후 오래된 자료를 명시한다.
- `AirQualityView.swift`는 기존 Weather Card와 차트 시간 선택 오버레이를 사용한다. 1시간 관측 농도 등급과 권역 일평균 예보 등급을 구분하며 관측 결측은 빈 구간으로 유지한다. 선택 옵션은 `AirKoreaSettingsView.swift`에 연결했다. 정확한 현재 위치 좌표는 세션에서만 사용한다.
- 검증 명령은 `xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` 및 `xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`이다. iPhone 18 Pro 시뮬레이터에서 신규 5개를 포함한 전체 63개 테스트가 통과했고, 앱·위젯의 서명 없는 기기용 Release 빌드가 성공했다. 별도 번들의 고정 응답 UI 테스트에서 기존 대시보드, 미세먼지 카드, 상세 열기, PM10·PM2.5 세그먼트 전환을 확인했다(`/tmp/yeongdu-air-ui.xcresult`). 실제 승인 키를 이용한 응답, 실기기 위치·백그라운드 갱신, Instruments 프레임 시간은 별도 검증 범위다.

## TestFlight 암호화 수출 규정(`ITSAppUsesNonExemptEncryption`) 설정

2026-12-02 (KST). TestFlight 업로드 시 반복적으로 표시되던 Missing Compliance 및 암호화 수출 규정 질문을 해소하기 위해 앱·Widget Extension·외부 의존성의 암호화 사용 내역을 점검하고 `ITSAppUsesNonExemptEncryption = false`를 반영했다.

- **암호화 사용 점검 결과**
  - 외부 라이브러리·프로젝트 생성 도구(`Package.swift`, `project.yml`) 없음.
  - Apple 시스템 제공 HTTPS(`URLSession`), Keychain(`Security`), 단방향 해시(`CryptoKit.SHA256.hash`)만 사용하며 비면제(Non-Exempt) 암호화는 사용하지 않는다.
- **주요 변경 및 검증 결과**
  - `YeongduWeather/Info.plist`에 `ITSAppUsesNonExemptEncryption` Boolean `false`를 추가했다. Debug/Release 모두 동일 `INFOPLIST_FILE`을 참조하며 중복·충돌하는 Build Settings(`INFOPLIST_KEY_ITSAppUsesNonExemptEncryption`)는 없다.
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (`BUILD SUCCEEDED`)
  - 빌드 산출물 `Release-iphoneos/YeongduWeather.app/Info.plist`에서 `plutil -extract ITSAppUsesNonExemptEncryption xml1 -o -` 실행 결과 `<false/>` (Boolean `false`) 포함을 확인했다.
- **미검증 사항**: 실제 App Store Connect / TestFlight 업로드 시 규정 질문 미표시 여부는 사용자 업로드 단계에서 확인한다.

## 날짜별 상세 화면 체감온도 최저·최고 범위 표시 전환

2026-12-02 (KST). 리팩터링 이후 날짜별 상세 날씨 화면(`ForecastDetailView`)에서 체감온도 선 그래프가 실제 기온 그래프와 유사하게 보이던 문제를 점검하고, 체감온도 선택 시 기존 중기예보의 최저·최고 기온 범위 표시 컴포넌트(`TemperatureRangeBarView`)를 재사용하도록 변경했다.

- **리팩터링 회귀 점검 결과**
  - `Shared/Models/WeatherValues.swift`(`ApparentTemperatureCalculator`), `Shared/Models/WeatherSnapshot.swift`, `Gateway/Normalization/KMAWeatherNormalizer.swift`, `ForecastDetailMetric.apparent.numericValue`를 대조한 결과 리팩터링으로 인한 계산식 변경이나 실제 기온 오주입 회귀 오류는 없었다.
  - 선 그래프가 실제 기온과 거의 동일하게 보였던 원인은 기상청 겨울철 체감온도 공식 적용 조건(`기온 <= 10.0°C` 및 `풍속 >= 1.3m/s`)을 벗어나는 영상 10°C 초과·약풍 구간에서 정책상 실제 기온 대체 추정값(`.airTemperatureFallback`)을 사용하고, 미풍 구간에서도 기온과의 차이가 작아 시간별 곡선 형태가 겹쳐 보였기 때문이다. 기존 체감온도 산출식 및 대체 추정 정책 자체는 변경하지 않았다.
- **주요 설계 결정**
  - **중기예보 최저·최고 범위 컴포넌트 재사용**: `ForecastDetailView`의 `dailyTemperatureRange` 내부 레이아웃을 공통 `temperatureRangeSection(title:lowCelsius:highCelsius:overallSpan:footnote:)`으로 추출해 `TemperatureRangeBarView`·타이포그래피·색상·여백·정렬을 그대로 재사용한다. `실제 온도` / `체감 온도` Segmented Control은 유지하며, `실제 온도` 선택 시 기존 시간별 선 그래프(`ForecastDetailChart`, 시간별 자료가 없는 중기 구간은 일별 범위)를 표시하고 `체감 온도` 선택 시 해당 날짜의 최저·최고 체감온도 범위 막대를 표시한다.
  - **진입 경로 일관성 보장**: 날짜별 상세 시트(`.conditions` / `.temperature`) 진입과 메인 화면 체감온도 카드·잠금 화면 위젯 딥 링크(`initialTopic == .apparent`) 진입 모두 동일한 Segmented Control과 최저·최고 체감온도 범위 표시 정책을 공유한다.
  - **날짜 경계·부분 커버리지·실제 기온 분리**: `ForecastDetailDay.apparentTemperatureRange`(`ApparentTemperatureRangeSummary`)는 해당 KST 날짜(`start..<end`, 다음 날 `00:00` 이후 제외)에서 실제로 산출된 체감온도(동일 시각 실황 우선)만으로 최저·최고를 계산하며 `daily.minTemperature`/`maxTemperature`를 절대 복사하지 않는다. 24개 정시 미만 제공 시 `"제공 시각 기준 체감온도 범위"` 제목과 제공 시각 수 안내를 표시하고, 산출식 값과 실제 기온 대체 추정값 포함 여부를 구분하며, 유효 체감온도가 없는 중기 구간 등에서는 기존 빈 상태 안내를 표시한다.
- **변경 파일 및 핵심 위치**
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailData.swift` (`ForecastDetailData.apparentTemperatureSpan`, `ForecastDetailDay.apparentTemperatureRange`, `ApparentTemperatureRangeSummary`, `collectedProvenances`)
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailView.swift` (`_temperatureMetric` 초기화·동기화, `metricSection`, `apparentTemperatureRange`, `temperatureRangeSection`)
  - `YeongduWeatherTests/WeatherNormalizationAndMergeTests.swift` (`forecastDetailApparentTemperatureRangePerDateAndSpan`)
- **빌드 및 검증 결과**
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:YeongduWeatherTests/WeatherNormalizationAndMergeTests -only-testing:YeongduWeatherTests/LocationsAndDashboardViewModelTests test` (`TEST SUCCEEDED` — 24시간·부분 시각·실황 우선 병합·KST 자정 경계 제외·중기 빈 상태·실제 기온 선 그래프 유지 검증 포함)
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (`BUILD SUCCEEDED`)
- **미해결 문제 및 다음 단계 작업 범위**
  - 코드상 미해결 기능·성능 회귀 없음. 실기기에서 날짜별 상세 시트 및 체감온도 타일 진입 시 `실제 온도` ↔ `체감 온도` 전환과 날짜 변경 시 범위 막대 시각 확인만 남아 있다.

## 코드 구조·책임 경계 및 가독성 리팩터링 완료

2026-12-02 (KST). `REFACTORING_PLAN.md`의 P0·P1 및 핵심 P2 항목을 4개의 독립 영역 커밋(`ac33b4f`, `2292dff`, `fc65a97`, `70dc341`)으로 나누어 단계별로 구현·검증했다. 사용자의 미커밋 `project.pbxproj`(`DEVELOPMENT_TEAM` 등 로컬 서명 설정)와 `AGENTS.md`를 보존하기 위해 타깃 파일 구성을 건드리지 않고 기존 파일 내 명확한 타입·함수 경계로 개선했다.

- **주요 개선 내역**
  - **공유 저장소 동시성 및 백그라운드 경계 통합 (`ac33b4f`)**: `Shared/Storage/WeatherSnapshotStore.swift`에 `AppGroupJSONFileIO`를 도입해 4개 App Group JSON 저장소(`WeatherSnapshotStore`, `WeatherRefreshDiagnosticsStore`, `WeatherPreferencesStore`, `SavedLocationsStore`)의 경로 해석·`NSLock` 동기화·원자적 임시 파일 교체·`completeUntilFirstUserAuthentication` 보호를 통일하고 `WeatherSnapshotStore.prune()`의 락 누락 경합을 수정했다. 또한 `YeongduWeatherApp.backgroundTask`의 Keychain 분기·재예약 오케스트레이션을 `WeatherBackgroundRefreshManager.handleAppRefreshTask`로 이관하고, 앱·백그라운드·위젯 3곳의 조회 결과 진단 기록을 `WeatherRefreshDiagnosticsStore.recordLoadResult`로 단일화했다.
  - **화면 모델·설정 DI 및 KST 포맷 단일화 (`2292dff`)**: `WeatherDeepLink.requestedMetric(from:)`과 `ForecastDetailTopic(deepLinkMetric:)`으로 위젯 딥 링크 해석을 분리하고, `WeatherAppViewModel.refreshCurrentLocation`을 5분 재사용(`tryReuseRecentCurrentLocation`)·행정명 병합(`mergedCurrentLocationContext`)·마지막 위치 폴백(`recoverWeatherFromLastKnownLocation`)으로 분해했다. `KMASettingsModel`과 `KMAWarningsState`에 의존성 주입 생성자와 구버전 호환 `KMAJSONCoding`을 적용했으며, 분산되어 있던 KST 타임스탬프·요일·전체 날짜·최고/최저 문자열을 `WeatherPresentationFormatter`로 통합했다.
  - **게이트웨이 파서·정규화·클라이언트 가독성 개선 (`fc65a97`)**: `KMAResponseParser.swift`의 중기 동적 키 컨테이너 헬퍼(`KMADynamicCodingKey`)와 강수/적설 범위·정성 파서(`parseBoundedAmount`)를 통합했다. `KMAWeatherNormalizer.swift`의 대형 병합 함수들을 단일 목적 단계(`supplementTodayAllDayConditionIfNeeded`, `mergeBoundaryDailyForecast`, `resolveDailySectionAvailability`, `resolveShortTermDailyExtrema`, `mergeSlotWind`)로 분해하고, `KMAUpstreamClient.parseRetryAfterSeconds`의 매 호출 `DateFormatter()` 생성을 락 보호 정적 인스턴스로 전환했다.
  - **상세 화면 데이터 분리·위젯 중복 제거 (`70dc341`)**: `ForecastDetailView`에 있던 대표 측정값 선택·수치 문자열 변환·빈 상태 문구·출처 수집을 `ForecastDetailData` 계층으로 이동했다. 홈 위젯 3종의 중복 폴백 분기를 `HomeWidgetContentContainer`로 통합하고, 일별 기온 범위 막대의 정규화·클램핑 수식을 `TemperatureRangeBarGeometry`로 추출해 앱(`Canvas` 유지)과 위젯(`Capsule`)이 공유하도록 했으며 `WeatherWeatherContentStack` 오타를 `WeatherPageContentStack`으로 정리했다.
- **검증 결과**
  - **성능 회귀 게이트(Release)**: `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:'YeongduWeatherTests/LocationsAndDashboardViewModelTests/measureDashboardSwipePerformanceMetrics()' test` 통과 (`PagePhaseBox` 격리·스와이프 위젯 리로드 0·로딩 전환 0·현재 위치 재요청 0 유지)
  - **전체 단위·회귀 테스트**: `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test` (**57개 테스트 전체 통과** — 동시 `save`/`prune` 경합 테스트 및 백그라운드 Keychain 정책 테스트 신규 2건 포함)
  - **기기용 Release 통합 빌드**: `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (`BUILD SUCCEEDED`)
- **남은 선택 후보 및 다음 단계**
  - 코드상 미해결 기능·성능 회귀 없음. 향후 신규 기상 API(ASOS, 자외선, 일출·일몰 등) 확장 시 `WeatherMetricsGridView` 타일 요약 헬퍼 도입 및 실기기 ProMotion(120Hz) Instruments 프로파일링 확인을 권장한다.

## 코드 가독성·유지보수성 리팩터링 계획 수립

2026-12-02 (KST). 기능 코드 변경 및 빌드 없이 전체 코드베이스(46개 Swift 파일, 17,332 LOC)를 13개 관점에서 분석하고 우선순위(`P0`/`P1`/`P2`/`유지`)와 5단계 실행 로드맵(R1~R5)을 `REFACTORING_PLAN.md`에 수립했다.

- **핵심 도출 항목**
  - **P0 (2건)**: `WeatherSnapshotStore.prune()`의 `writeLock` 누락 경합 수정 및 4개 App Group JSON 저장소의 원자 파일 쓰기 통합(`P0-1`), `YeongduWeatherApp.backgroundTask`·`WeatherBackgroundRefreshManager`·`WeatherWidgetTimelineAssembler`·`WeatherAppViewModel`에 3중 분산된 Keychain 예외 처리 및 `WeatherLoadResult` 진단 기록 통합(`P0-2`).
  - **P1 (8건)**: `WeatherAppViewModel` 딥 링크·현재 위치 헬퍼 정리(`P1-1`), `WeatherSettingsView.swift` 내 `KMASettingsModel`/`KMAWarningsState` 분리 및 DI 테스트화(`P1-2`), `KMAWeatherGatewayEngine.swift` 4개 책임 분리(`P1-3`), `KMAWeatherNormalizer.swift` 대형 병합 함수 분해(`P1-4`), `ForecastDetailView` 계산 로직을 `ForecastDetailData`로 이동(`P1-5`), `KMAResponseParser.swift` DTO/파서/값 디코더 분리(`P1-6`), 홈 위젯 폴백 중복 제거 및 기온 범위 막대 수식만 공통화(`P1-7`), KST 타임스탬프·요일 포맷 중복 및 `parseRetryAfterSeconds` `DateFormatter` 매 호출 생성 제거(`P1-8`).
  - **P2 (4건) 및 유지 (7개 영역)**: 대시보드 크롬 분리, `GatewayHTTPWeatherClient` 정책 정리, 위젯 문자열 헬퍼 통합, `WeatherMetricsGridView` 요약 헬퍼 정리. `KMACalendar`·`GridCoordinate`·`WeatherRepository`·`DomesticLocationCatalog`·`WeatherBackdrop` 등은 현재 구조 유지.
  - **성능 보호 기준**: `PagePhaseBox` 격리, `selectedPage` 지연 저장, `shortNameByID` 분리, `.loading`/5분 위치 재사용, `WeatherAtmosphereView` 유지, `CompactHeaderMaskModifier`, `TemperatureRangeBarView` `Canvas` 유지 등 7개 금지 패턴과 Release 성능 회귀 게이트를 명시했다.
- **변경 파일**: `REFACTORING_PLAN.md` (신규), `HANDOFF.md` (갱신). 기능 코드 및 빌드 미변경.
- **다음 단계 작업 범위**: `REFACTORING_PLAN.md`의 **Phase R1 (`P0-1`, `P0-2`)** 부터 단계별로 구현·테스트·커밋을 진행한다.

## 메인 화면 지역 전환 및 스크롤 성능 개선

2026-12-02 (KST). 메인 화면(`WeatherDashboardView`) 좌우 지역 전환 시 미세한 프레임 저하·끊김의 근본 원인을 분석·계측하고, 기존 디자인·애니메이션·반투명 재질을 유지한 채 최소 범위로 최적화했다. 상세 분석·전후 실측 비교·남은 병목은 `PERFORMANCE.md`에 정리했다.

- **주요 설계 결정**
  - **지역명 축약 경로 분리(`DomesticLocationCatalog.shortNameByID`)**: 메인 화면 표시용 `shortDisplayName(for:)`가 3,837행 전체 검색 인덱스(`searchPaths`·Regex·격자 환산·Unicode 정규화)를 메인 스레드에서 초기화하던 병목을 분리해 TSV 앞 4개 행정명 컬럼만 읽는 초경량 테이블로 전환했다. 검색 인덱스 내부의 Swift Regex 2종도 동등한 순수 문자열 함수(`splitDistrict`, `numberedDongBase`)로 대체했다.
  - **페이지별 `@Observable` 관찰 격리 및 스와이프 경로 정리(`WeatherAppViewModel`)**: 단일 `pagePhases` 딕셔너리 대신 페이지별 경량 `PagePhaseBox`를 도입해 한 지역의 갱신이 형제 페이지 SwiftUI `body`를 무효화하지 않도록 격리했다. `selectedPage` 변경 시 동기 디스크 쓰기·`WidgetCenter` 리로드를 제거하고 정착 후 백그라운드 지연 저장(`350ms` 디바운스 + `scenePhase` `.inactive`/`.background` 시 `flushPendingSelectionPersistence()`)으로 분리했으며, 자동 갱신은 `180ms` 디바운스·취소 처리했다. 캐시가 신선한 지역은 `.loading` 상태 왕복 없이 즉시 유지하고, 최근 5분 내 정상 확인된 `.currentLocation` 재방문 시 불필요한 GPS/역지오코딩을 생략한다.
  - **뷰·배경·레이아웃 비용 절감**: `WeatherDashboardView`의 이중 `GeometryReader`를 단일화하고 `showsCompactHeader == true`일 때만 `.mask`를 적용하는 `CompactHeaderMaskModifier`를 도입했으며, `±2` 인접 페이지 윈도우(최대 5페이지)로 원거리 페이지의 오프스크린 재질 비용을 제한하고 상세 시트(`dashboardDetailRequest != nil`) 표시 중 배경 애니메이션을 일시 정지했다. `WeatherBackdrop`의 `WeatherAtmosphereView`에서 `.id(theme.kind)` 파괴·재생성을 제거하고 구름 `Path`·방사형 그라디언트 `Shading`을 재사용했으며, `DailyForecastCardView`의 `TemperatureRangeBarView`를 `GeometryReader`에서 `Canvas`로 교체했다.
  - **계측 보강**: `WeatherAppViewModel`에 `OSSignposter(subsystem: "com.yeongdu.YeongduWeather", category: "DashboardPerformance")` 계측 지점을 추가했다.
- **변경 파일 및 핵심 위치**
  - `YeongduWeather/Location/DomesticLocationCatalog.swift` (`shortNameByID`, `splitDistrict`, `numberedDongBase`)
  - `YeongduWeather/Data/WeatherRepository.swift` (`needsRefresh(for:)`)
  - `YeongduWeather/Features/Dashboard/WeatherAppViewModel.swift` (`PagePhaseBox`, `scheduleSelectedPagePersistence`, `flushPendingSelectionPersistence`, `scheduleSelectionAutoRefresh`, `OSSignposter`)
  - `YeongduWeather/App/YeongduWeatherApp.swift` (`.inactive`/`.background` 시 선택 페이지 저장 플러시)
  - `YeongduWeather/Features/Dashboard/WeatherDashboardView.swift` (단일 `GeometryReader`, `CompactHeaderMaskModifier`, `isWithinActiveWindow`, 상세 시트 중 배경 일시 정지)
  - `YeongduWeather/DesignSystem/WeatherBackdrop.swift` (`WeatherAtmosphereView` 유지, 구름 `unitEllipsePath`·`vaporShading` 재사용)
  - `YeongduWeather/Features/Dashboard/DailyForecastCardView.swift` (`TemperatureRangeBarView` `Canvas` 전환)
  - `YeongduWeatherTests/LocationsAndDashboardViewModelTests.swift` (`measureDashboardSwipePerformanceMetrics` 성능 회귀 테스트)
  - `PERFORMANCE.md` (병목 분석·전후 실측·재현 방법·미검증 항목 보고서)
- **빌드 및 검증 결과**
  - Release 시뮬레이터 전후 계측(`measureDashboardSwipePerformanceMetrics`, iPhone 18 Pro Simulator): `cold_shortDisplayName_ms` `5,164.135ms → 30.974ms`, `sync_selectedPage_max_ms` `35.369ms → 0.070ms` (`avg` `5.848ms → 0.016ms`), 형제 페이지 관찰 무효화 `2 → 0`, 캐시 `.loading` 전환 `21 → 0`, 스와이프 위젯 리로드 `29 → 0`, 신선한 현재 위치 재요청 `3 → 0`.
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test` (전체 55개 테스트 통과)
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (`BUILD SUCCEEDED`)
- **미해결 문제 및 다음 단계 작업 범위**
  - 현재 환경의 `xcrun xctrace` 제약으로 Instruments 실측 및 실기기 ProMotion(120Hz) Animation Hitches·GPU 필레이트 검증은 미검증 상태다. 실기기 Release/Profile 빌드에서 `DashboardPerformance` signpost와 함께 Animation Hitches/SwiftUI/Core Animation 확인이 필요하다.

## 체감온도 대체 추정 정책 및 상세 차트 단절 개선

2026-12-01 (KST). 날짜별 상세 기상 화면에서 겨울철 약풍(`V < 1.3m/s`, `0m/s` 포함) 또는 영상 10°C 초과 구간이 차트에서 누락되어 일부 시간대만 표시되던 문제를 해결하고 앱·위젯 전반의 체감온도 정책을 통일했다.

- **주요 설계 결정**
  - **5단계 상태 구분(`ApparentTemperatureValue`)**: 공식 API 직접 제공(`.officialProvided`), 기상청 산출식 계산(`.calculated` — 여름 Stull 습구온도 / 겨울 JAG/TI 풍속냉각), 실제 기온 기반 대체 추정(`.airTemperatureFallback`), 필수 입력 데이터 부족(`.insufficientInput`), 기온 데이터 결측(`.unavailable`)을 명확히 분리했다.
  - **산출식 범위 준수 및 대체 추정 정책**: 공식 JAG/TI(`Ta <= 10.0°C`, `V >= 1.3m/s`, `m/s × 3.6 = km/h`) 및 여름철 Stull 산출식의 적용 범위를 임의 확장하지 않고, 범위를 벗어났으나 기온과 정량 풍속(0m/s 이상)·습도가 정상 존재할 때만 실제 기온을 대체 추정값으로 사용한다. 풍속·습도 누락이나 정성 풍속은 0으로 처리하지 않고 `.insufficientInput`(`nil`)으로 유지해 실제 결측 구간만 차트의 `'수치 없음'`으로 표시한다.
  - **상세 차트 연속성·종단 공백 보정 및 출처 구분**: 산출값과 실제 기온 대체값 전환 시 단일 연속 곡선·최고/최저 계산을 유지하면서, 대체 추정 시각은 속 빈 원형 점 마커와 범례(`실제 기온 대체`)·선택 시각 요약(`예보 기온 대체 추정` 등)·하단 안내문으로 공식 산출값과 구분했다. 또한 23시 정시 예보가 존재할 때 `23:30~24:00` 구간이 `'수치 없음'`으로 잘못 음영 표시되던 공백 판정을 보정했다.
  - **구버전 디스크 캐시 호환 및 전체 일관성**: `CurrentConditions`·`HourlyForecast` 디코딩 시 기존 캐시의 구버전 `outsideFormulaDomain` 항목을 저장된 기온·습도·풍속으로 자동 재평가해 재조회 전에도 즉시 연속 그래프가 표시되게 했으며, 메인 히어로·상세 타일·기상 상태/체감온도 상세 시트·잠금 화면 체감온도 위젯이 동일한 포맷과 계산기를 공유한다.
- **변경 파일 및 핵심 위치**
  - `Shared/Models/WeatherValues.swift` (`ApparentTemperatureValue` 5단계 모델·구버전 호환 `Codable`, `ApparentTemperatureCalculator`)
  - `Shared/Models/WeatherSnapshot.swift` (`CurrentConditions`, `HourlyForecast` 디코딩 시 자동 재평가)
  - `YeongduWeather/DesignSystem/WeatherPresentationFormatter.swift` (`apparentTemperatureHeroText`, `apparentTemperatureDetail`, `apparentTemperatureUnavailableReason`)
  - `YeongduWeather/Features/ForecastDetail/ForecastDetailData.swift`, `ForecastDetailChart.swift`, `ForecastDetailView.swift`
  - `YeongduWeatherWidget/Views/LockScreenWeatherWidgetViews.swift` (`.apparent` 지표 출처 노트 구분)
  - `YeongduWeatherTests/WeatherNormalizationAndMergeTests.swift`, `YeongduWeatherTests/LocationsAndDashboardViewModelTests.swift`
- **빌드 및 검증 결과**
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO -only-testing:YeongduWeatherTests/WeatherNormalizationAndMergeTests -only-testing:YeongduWeatherTests/LocationsAndDashboardViewModelTests -only-testing:YeongduWeatherTests/WeatherWidgetTests CODE_SIGN_IDENTITY=- test` (3개 스위트 28개 테스트 전체 통과 — 정읍시 2026-12-02 24시간 연속 체감온도 차트, 계절·풍속·단위·결측·중기 미지원·구버전 캐시 복원 검증 포함)
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (`BUILD SUCCEEDED`)
- **미해결 문제 및 다음 단계 작업 범위**
  - 코드상 미해결 기능 문제는 없으며, 실기기에서 정읍시 등 실제 기상청 실시간 응답 기반 체감온도 상세 차트 터치·드래그 및 잠금 화면 체감온도 위젯 표시 확인만 남아 있다.

## 저장 지역 표시명 및 10일 일별 예보

2026-12-01 (KST). 검색 결과는 상위 행정구역을 포함한 전체 이름을 유지한다. 저장 지역의 화면 표시명은 공식 격자표의 행정구역 계층에서 구한다. 특별시·광역시·특별자치시 자체의 명칭은 간략히 표시한다. ID, 저장된 이름, 격자, 사용자 지정명은 그대로 유지하며 현재 위치는 기존 이름 설정을 사용한다.

- `DomesticLocationCatalog.swift`의 `shortDisplayName(for:)`을 대시보드, 지역 목록, 상세 화면 연결, 홈·잠금 위젯에서 사용한다.
- `MidTermRegionCatalog.swift`는 공식 육상 권역과 기온 지점 코드를 분리한다. 전국 행정구역의 육상 코드를 반환하고, 해당 기온 지점이 없는 행정구역은 육상예보만 조회한다. 기온값은 다른 도시로 대체하지 않는다. `WeatherRepository.swift`는 저장된 행정구역 코드에서 중기 코드를 다시 구하므로 재등록이 필요 없다.
- `KMAWeatherGatewayEngine.swift`, `KMABaseTimeCalculator.swift`, `KMAWeatherNormalizer.swift`는 각 응답의 발표일(KST)과 실제 유효일로 단기·중기를 병합한다. 중복일에는 단기 값을 우선하며 중기 장애 시 단기는 계속 표시한다. 2026-11-26 이후 중기 18시 단일 회차 및 기존 배포 지연 정책을 유지한다. 일별 목록은 오늘부터 최대 10일이며, 정보가 있는 날짜 수를 카드 제목에 표시한다.
- 최신 회차의 당일 TMN/TMX를 우선하고, 누락된 값은 같은 격자·유효일의 공식 캐시, 필요 시 당일 02시 회차 한 번으로 보완한다. 24개 정시 온도가 모두 유효할 때만 시간별 극값을 계산한다. 오늘 값에 내일 예보를 대신 표시하지 않는다. 막대와 오늘 위치 점의 공통 온도 범위는 표시되는 날짜와 현재 기온으로 계산한다.
- 중기예보는 공공데이터포털의 별도 서비스 활용신청이 필요하다. 활용승인 뒤 동일 일반 인증키를 사용한다. 코드 출처는 중기예보 활용가이드 261127과 별첨 지점표(2025.12), 단기예보 TMN/TMX 제공 시각은 단기예보 활용가이드 261019의 회차별 표를 따랐다. [공공데이터포털 중기예보](https://www.data.go.kr/data/15059468/openapi.do) · [공공데이터포털 단기예보](https://www.data.go.kr/data/15084084/openapi.do)
- iPhone 18 Pro 시뮬레이터 회귀 테스트 53개와 앱·위젯 서명 없는 Release 통합 빌드가 통과했다. 공식 지점표의 육상·기온 코드 178종과 대조했다. 저장·신규 표시명, 정읍 10일 날짜, 중기 서비스 거부 폴백, 발표일 차이, 당일 최고·최저의 02시 회차·캐시 재사용, 오프라인 반환과 위젯 타임라인을 픽스처로 검증했다. 격리된 SwiftUI 픽스처 UI 테스트에서 정읍시의 짧은 제목, 요약 최고·최저, 10일 예보 제목과 10번째 행까지의 스크롤을 확인했다. UI 결과는 `/tmp/yeongdu-jeongeup-forecast-ui-recheck.xcresult`에 있다. 후속 검증 범위는 실제 인증키의 상품별 응답과 실기기 홈·잠금 화면 위젯 표시다.

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## 잠금 화면 직사각형 현재 날씨 가독성

- 후속 캡처 기준으로 기온·아이콘·상태·최고·최저를 17pt로 통일했다. 세로 공간에 따라 전체 글자를 줄이던 분기는 제거하고 한 줄의 가로 공간이 부족할 때만 상태와 최고·최저 글자가 줄어든다. 실기기에서 캘린더와 나란히 비교하는 검증은 남아 있다.

- `LockScreenWeatherWidgetViews.swift`의 현재 날씨는 기온 19pt, 아이콘 17pt, 상태 16pt, 최고·최저 15pt와 2pt 행 간격을 기본으로 사용한다. 좁은 세로 공간에는 17/15/14/13pt 배치를 사용한다. 최고·최저의 시스템 보조 명도와 단색 SF Symbol을 유지하고, 긴 문구는 가로 공간이 부족한 행에서만 축소한다.
- iPhone 18 Pro 시뮬레이터 앱·위젯 통합 빌드 및 회귀 테스트 49개가 통과했다.
- 격리된 시뮬레이터 미리보기에서 160×65pt 흰색과 135×55pt 청록색 단색의 세 줄과 음수 두 자릿수 기온을 캡처로 확인했다. 실제 잠금 화면 색상 변경 및 캘린더와 나란히 배치한 실기기 비교는 미검증이다.

## 전국 행정구역 날씨 검색

2026-12-01 (KST). 기존 검색은 중기예보 대표 지점과 하드코딩한 일부 도시·구를 합친 목록에만 의존했다. 앱 검색에는 결과 개수 제한이나 중기 코드로 결과를 제외하는 필터가 없었다. MapKit 검색은 사용하지 않았고, 역지오코딩은 현재 위치 표시용이었다. 위젯의 위치 검색 UI는 기존 25건 제한을 사용한다.

- `DomesticLocationCatalog.swift`와 `KMAForecastLocations.tsv`는 기상청의 전국 3,837개 육상 행정구역 지점을 기존 목록에 보완한다. 공식 표에 개별 시가 빠진 복합 행정구역은 기존 시 항목도 검색한다. 좌표가 0인 이어도 해상 지점 두 건은 행정구역 검색 범위에서 제외했다. 대표 위·경도를 기존 DFS 변환에 전달하고, 환산값과 기상청의 등록 격자가 다른 경계 지점은 등록 격자를 사용한다.
- 전체 행정구역명과 부분·계층 복합 검색을 지원한다. 공백, 일부 구 행정구역명, 번호가 있는 행정동의 통칭을 검색에 반영한다. 예를 들어 비산동은 구미 비산동과 안양 비산1·2·3동을 구분해 표시한다. 기존 즐겨찾기 및 현재 위치의 매핑과 ID를 유지하며, 신규 지점의 중기 코드는 기존에 명시적으로 매핑된 해당 행정구역·상위 시군구에서만 상속한다. 단기·실황 조회는 중기 코드와 독립적이다.
- `LocationsManagementView.swift`는 기존 검색 화면에서 180ms 디바운스, 이전 검색 취소, 결과 캐시를 사용한다. `project.pbxproj`는 앱·위젯·테스트에 같은 자료를 포함한다. `GridAndCatalogTests.swift`에서 검색·격자·중기 없는 단기 조회를 검증한다.
- 좌표는 기상청 2026년 3분기 자료다. 공공데이터포털 출처표시 조건이 명시된 2610 활용가이드 첨부 XLSX와 기상자료개방포털 XLSX의 SHA-256이 동일함을 확인했다. 이후 새 공식 XLSX로 `python3 scripts/update-kma-location-catalog.py <좌표표.xlsx>`를 실행해 갱신한다. 이 목록의 동은 기상청 제공 행정동 기준이며 모든 법정동이나 폐지 지명 이력을 포함하지 않는다. [공공데이터포털 단기예보·이용 조건](https://www.data.go.kr/data/15084084/openapi.do) · [기상청 좌표 자료](https://data.kma.go.kr/community/board/detailBoard.do?bbrdTypeNo=4&bbrdNo=70342)

**검증.** iPhone 18 Pro 시뮬레이터 회귀 테스트 49개, 격리된 픽스처 UI 테스트 1건과 서명 없는 기기용 Release 빌드가 통과했다. 서울·세종·안양·정읍·고창·울릉·평촌동·신태인읍·내장상동을 검색했고, UI에서 여러 비산동을 구분해 구미 비산동의 날씨 미리보기를 열었다. 실제 기상청 인증 호출과 실기기 검색은 미검증이다. UI 결과는 `/tmp/yeongdu-location-search-ui.xcresult`에 있다.

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## 백그라운드 앱 새로고침 설정 복구 및 위젯 독립 기상 갱신 구현

2026-12-01 (KST). 메인 앱 번들의 `UIBackgroundModes`(`fetch`) 누락을 수정하고, 백그라운드 작업 중복 예약 방지·만료 취소 처리, 앱-위젯 간 Keychain 공유 기반 위젯 독립 기상청 API 갱신, 선택적 API 호출 최적화 및 API 설정 화면 갱신 진단 표시를 구현했다.

- **주요 설계 결정**
  - **백그라운드 실행 설정 및 스케줄링 보완**: `YeongduWeather/Info.plist`에 `UIBackgroundModes = [fetch]`를 추가하고 기존 `BGTaskSchedulerPermittedIdentifiers`(`xyz.yeongdu.yeongduweather.refresh`)와 `CFBundleDisplayName`(`영두날씨`)을 유지했다. `WeatherBackgroundRefreshManager`는 대기 중인 요청이 이미 있을 때 반복 제출로 `earliestBeginDate`(45분)가 계속 뒤로 밀리지 않도록 기존 요청을 보존하며, `BGTaskScheduler.Error`(`notPermitted` 등)와 작업 만료(`Task.isCancelled`) 시 비동기 네트워크 취소를 처리한다.
  - **Keychain 공유 및 잠금 해제 후 접근성 마이그레이션**: 앱과 위젯 엔타이틀먼트에 `keychain-access-groups`(`$(AppIdentifierPrefix)xyz.yeongdu.yeongduweather`)를 추가해 기존 앱 저장 인증키를 재입력 없이 위젯에서 읽도록 구성했다. `KMAKeychainStore`는 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`가 아닌 기존 항목만 안전하게 마이그레이션하며, 재부팅 직후 최초 잠금 해제 전(`errSecInteractionNotAllowed`, `-25308`)에는 키 미등록으로 오인하지 않고 마지막 정상 캐시를 유지한다.
  - **위젯 독립 갱신 및 API 호출량 최적화**: `WeatherWidgetTimelineAssembler.makeDefault`에서 기존의 캐시 전용 스텁(`WidgetCacheOnlyClient`)을 제거하고 10초 제한 세션 기반 `EmbeddedGatewayWeatherClient`와 읽기·쓰기 `WeatherSnapshotStore`를 연결했다(최소 10분 유지·최대 30분 주기, `.after` 30~60분 정책). `KMAWeatherGatewayEngine`은 공유 디스크 스냅샷의 초단기·단기·중기 발표 회차가 이미 최신이면 초단기실황(`getUltraSrtNcst`) 1건만 호출하고 중기예보(06·18시) 중복 호출을 생략한다. `WeatherRepository`는 타 프로세스가 갱신한 디스크 스냅샷을 즉시 감지해 중복 네트워크 호출을 방지한다.
  - **공유 갱신 진단 상태**: App Group 내 `WeatherRefreshDiagnosticsStore`에 실제 API 성공 시각, 공유 캐시 갱신 시각, 백그라운드 실행·API 성공 시각, 위젯 Timeline 생성·API 성공 시각, 예약 성공 여부, 다음 요청 시각, 정제된 오류 코드(인증키·URL·좌표 미포함)를 분리 기록하고 `KMASetupView`에서 확인할 수 있게 했다.
- **변경 파일 및 핵심 위치**
  - `YeongduWeather/Info.plist`, `YeongduWeather/YeongduWeather.entitlements`, `YeongduWeatherWidget/YeongduWeatherWidget.entitlements`
  - `YeongduWeather/Data/WeatherBackgroundRefreshManager.swift`, `YeongduWeather/App/YeongduWeatherApp.swift`
  - `Gateway/Security/KMAAuthAndRedaction.swift` (`KMACredentialError`, `KMAKeychainStore.migrateAccessibilityIfNeeded`)
  - `Gateway/Client/KMAWeatherGatewayEngine.swift`, `Gateway/Normalization/KMAWeatherNormalizer.swift` (`normalizeNowcastOnly`, `preservingFreshMidTerm`, 취소 전파)
  - `YeongduWeather/Data/WeatherGatewayClient.swift`, `YeongduWeather/Data/WeatherRepository.swift`, `Shared/Storage/WeatherSnapshotStore.swift` (`WeatherRefreshDiagnosticsStore`, 파일 보호 수준 및 프로세스 간 디스크 최신본 동기화)
  - `Shared/WidgetSupport/WeatherWidgetTimelineAssembler.swift`, `YeongduWeather/Features/Dashboard/WeatherAppViewModel.swift`, `YeongduWeather/Features/Settings/WeatherSettingsView.swift`
  - `YeongduWeatherTests/WeatherWidgetTests.swift` (번들 `Info.plist`, 예약 보존·오류 기록, 위젯 독립 갱신·선택적 1건 호출·프로세스 동기화, 잠금 Keychain 폴백·마이그레이션 테스트 추가)
- **빌드 및 검증 결과**
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test` (7개 스위트 47개 테스트 전체 통과)
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (`BUILD SUCCEEDED`)
  - 로컬 Release Archive(`xcodebuild ... archive`) 산출 `YeongduWeather.app/Info.plist`에서 `UIBackgroundModes = [fetch]`, `BGTaskSchedulerPermittedIdentifiers = [xyz.yeongdu.yeongduweather.refresh]`, `CFBundleDisplayName = 영두날씨` 반영 확인.
- **미해결 문제 및 실기기 미검증 항목**
  - 코드상 미해결 문제는 없으나, Keychain Sharing 엔타이틀먼트가 추가되었으므로 실기기·Archive 서명 시 Xcode Automatic Signing으로 프로비저닝 프로파일 갱신이 필요하다.
  - 실기기에서 iOS의 실제 `BGAppRefreshTask` 자동 스케줄링 실행 시점, 기기 잠금 상태에서의 실제 Keychain 공유 조회 및 기상청 실시간 API 호출, WidgetKit 타임라인 예산에 따른 실제 백그라운드 위젯 갱신 주기는 실기기 검증이 필요하다(개발 검증 시 Xcode 디버거에서 `_simulateLaunchForTaskWithIdentifier:` 사용 가능).
- **다음 단계 작업 범위**
  - 실기기 서명 빌드 설치 후 잠금 상태 위젯 독립 갱신 및 `기상청 API` 설정 화면의 갱신 상태 진단 기록 확인, 사용자 승인 후 TestFlight 아카이브 배포 검증.

## 잠금 화면 직사각형 현재 날씨 위젯(`accessoryRectangular`) 디자인 개선

2026-12-01 (KST). Apple 기본 날씨 잠금 화면 직사각형 현재 날씨 위젯을 기준으로 `RectangularAccessoryWeatherView`의 정보 배치, 타이포그래피, 정렬 및 잘림 문제를 수정했다.

- **주요 설계 결정**
  - 기존 상단 행의 지역명·위치 아이콘·`Spacer`·과도한 `.title2` 기온과 하단 `.caption2` `'· 저장됨'` 표기를 제거하고, 좌측 정렬 3줄 구조(`1줄: SF Symbol + 현재 기온`, `2줄: 기상 상태 문자열`, `3줄: 최고:X° 최저:Y°`)로 변경했다.
  - WidgetKit 기본 `widgetContentMargins`와 투명 `containerBackground`를 유지하고 중복 내부 `padding`·고정 크기·`clipped()` 없이 `ViewThatFits(in: .vertical)` 3단계 시스템 서체 계층(`.title3`/`.subheadline`/`.footnote` → `.headline`/`.footnote`/`.footnote` → `.subheadline`/`.caption`/`.caption`)으로 화면 크기·Dynamic Type 변화 시 세로 잘림을 방지했다.
  - 1줄 `HStack(alignment: .firstTextBaseline)`과 `.symbolRenderingMode(.hierarchical)`·`.widgetAccentable()`로 아이콘·기온 수직 정렬과 잠금 화면 단색·vibrant·사용자 색상·Always-On 렌더링 호환성을 맞췄다.
  - 정상 캐시 조회 시 `'저장됨'` 문구는 표시하지 않되, 실황과 시간별 예보가 모두 만료된 빈 스냅샷(`isExpiredSnapshot`) 및 권한·API 키·오류 상태는 간결한 좌측 정렬 대체 상태로 분리해 만료 데이터가 현재 날씨로 오인되지 않도록 했다.
  - 기상청 API 클라이언트, 예보 병합·캐시·타임라인 정책, App Intents 지역 선택(`SelectWeatherLocationIntent`·`ConfigureLockScreenWeatherIntent`), 딥 링크, 위젯 `kind`, 홈 화면 위젯 및 다른 잠금 화면 지표 위젯은 변경하지 않았다.
- **변경 파일 및 핵심 위치**
  - `YeongduWeatherWidget/Views/LockScreenWeatherWidgetViews.swift` (`RectangularAccessoryWeatherView`: 현재 날씨 3줄 레이아웃·만료/오류 대체 상태·접근성 요약)
  - `YeongduWeatherWidget/YeongduWeatherWidget.swift` (`WidgetPreviewSamples` 및 `#Preview("잠금 화면 Rectangular")`: 영하 두 자릿수, 긴 한국어 상태·부분 결측, 만료·오류 프리뷰 추가)
  - `YeongduWeatherTests/WeatherWidgetTests.swift` (`rectangularCurrentWeatherFormattingAndDeepLinkRegression`: 현재 날씨 잠금 화면 딥 링크 보존, 영하 두 자릿수·긴 상태·부분 결측 포맷 검증)
- **빌드 및 검증 결과**
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO -only-testing:YeongduWeatherTests/WeatherWidgetTests CODE_SIGN_IDENTITY=- test` (8개 테스트 전체 통과)
  - `xcodebuild -project YeongduWeather.xcodeproj -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (`BUILD SUCCEEDED`)
  - 동일 픽스처 데이터로 표준(`157×58`)·소형(`146×54`) 영역의 수정 전후 시뮬레이터 렌더링 스냅샷을 비교해 좌측 정렬, 아이콘-기온 기준선 정렬, 영하 두 자릿수(`-12°`, `최고:-10° 최저:-18°`), 긴 상태(`구름많고 비 · 낙뢰`), 부분 결측(`최고:17° 최저:--`), 만료 캐시 상태에서 잘림 없음을 확인했다.
- **미해결 문제 및 실기기 미검증 항목**
  - 코드상 미해결 기능 문제는 없다.
  - 실기기 잠금 화면에서의 vibrant/사용자 지정 색상 틴트, Always-On Display 밝기 전환, 잠금 상태 개인정보 마스킹 및 실제 기상청 실시간 응답 표시는 실기기 미검증 상태다.
- **다음 단계 작업 범위**
  - 실기기 잠금 화면에서 기본 날씨 위젯(`날씨`) 및 선택형 위젯(`잠금 화면 날씨` → 현재 날씨) 배치·색상 테마·Always-On·탭 딥 링크 동작 확인, 필요 시 사용자 승인 후 TestFlight 배포 검증 진행.

## 메인 앱 홈 화면 표시 이름

2026-12-01 (KST). `YeongduWeather/Info.plist`에 `CFBundleDisplayName = 영두날씨`를 추가했다. Debug·Release에서 같은 파일을 사용하며 위젯 표시 이름도 영두날씨다.

`xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' -archivePath /tmp/yeongdu-weather-plist.owUdQ2/YeongduWeather-DisplayName.xcarchive archive`가 성공했다. Archive의 앱과 위젯 plist에서 각각 표시 이름을 확인했다. 실기기 홈 화면과 App Store Connect는 미검증이다. 다음 배포 검증은 사용자 승인 후 진행한다.

## TestFlight 위젯 번들 표시 이름

2026-12-01 (KST). `YeongduWeatherWidget/Info.plist`에 `CFBundleDisplayName = 영두날씨`를 추가했다. 위젯 Debug·Release는 모두 `GENERATE_INFOPLIST_FILE = YES`와 같은 `INFOPLIST_FILE`을 사용한다. Xcode가 이 파일과 자동 생성 항목을 병합한다. 저장소에서 XcodeGen·Tuist 원본 설정은 확인되지 않았다. 앱·위젯의 기존 번들 ID, 권한 및 서명 설정을 유지했다.

Xcode 27.2에서 기기용 Release 통합 빌드와 기존 프로파일을 사용한 로컬 서명 Archive에 성공했다. Debug 산출 plist와 Release 앱에 내장된 위젯 plist, 서명 Archive에 내장된 위젯 plist에서 표시 이름을 확인했다. 생성된 앱·위젯의 번들 ID, 실행 파일, 버전, 최소 OS, 위치 권한 문구와 앱 아이콘·시작 화면·WidgetKit 확장 선언도 확인했다. Archive의 앱과 내장 위젯은 `codesign --verify --deep --strict`를 통과했다. 초기 샌드박스 빌드에서 Preview 매크로가 실패해 Release는 샌드박스 밖에서 재실행했다. Debug는 생성된 위젯 plist까지 확인했다.

```sh
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' -archivePath /tmp/yeongdu-weather-plist.owUdQ2/YeongduWeather-Signed.xcarchive archive
```

App Store Connect 검증과 TestFlight 업로드는 수행하지 않았다. 다음 범위는 사용자 승인 후 배포용 내보내기 및 App Store Connect 검증이다.

## 영두날씨 앱 아이콘

2026-12-01 (KST). 일출과 바람을 형상화한 불투명 1024×1024 PNG를 `YeongduWeather/Assets.xcassets/AppIcon.appiconset`에 추가했다. `project.pbxproj`의 앱 리소스 단계와 Debug·Release 기본 아이콘을 `AppIcon`으로 연결했다. [Apple 앱 아이콘 에셋 카탈로그](https://developer.apple.com/documentation/xcode/configuring-your-app-icon)

`xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' CODE_SIGN_IDENTITY=- build`로 앱·위젯 빌드가 통과했다. 시뮬레이터 설치, 빌드된 120px 아이콘, 앱 번들의 `CFBundleIconName`을 확인했다. 실제 홈 화면의 아이콘 표시와 실기기 설치는 미검증이다.

## 설정형 잠금 화면 날씨 위젯

- `YeongduWeatherWidget.swift`의 기존 확장에 `WidgetBundle`을 두고 갤러리 항목 **잠금 화면 날씨**를 추가했다. 기존 홈 화면과 이전에 배치한 잠금 화면 위젯은 기존 위젯 식별자를 사용한다.
- `WeatherWidgetConfigurationIntent.swift`에서 각 위젯의 위치와 표시 항목을 독립적으로 선택한다. `LockScreenWeatherWidgetViews.swift`의 인라인은 아이콘과 한 줄 값, 원형은 기온 범위·강수확률·습도 게이지 또는 풍향과 수치, 직사각형은 현재 날씨·시간별·일별 예보와 강수확률 막대 및 단일 지표 요약을 제공한다. 현 데이터 범위는 [WEATHER_METRICS.md](WEATHER_METRICS.md)에 있다. [Apple 위젯 가이드라인](https://developer.apple.com/design/human-interface-guidelines/widgets)
- `WeatherWidgetTimelineProvider.swift`는 같은 타임라인 조립기와 기존 공유 스냅샷을 사용한다. `WeatherWidgetTimelineAssembler.swift`와 `WeatherWidgetEntry.swift`는 현재 관측과 정확한 KST 당일 예보를 선택형 뷰에 전달한다. 위치명, 온도와 풍속 단위는 기존 App Group 설정을 따른다. 위젯은 등록 상태 플래그와 공유 캐시로 동작하며 인증키는 앱의 Keychain에서 관리한다. 실황 관측을 사용할 수 없는 미래 엔트리는 해당 시각에 제공된 예보를 사용한다.
- `WeatherAppViewModel.swift`의 위젯 딥 링크가 지역을 먼저 선택한 뒤 기존 상세 시트를 연다. 현재 날씨, 키 설정 안내와 상세 자료가 없는 항목은 지역 메인 화면으로 이어진다. 새 식별자는 앱의 자료·설정 변경 및 백그라운드 갱신 시 기존 위젯 식별자와 함께 리로드 요청을 받는다.

지원 항목은 현재 날씨, 기온 범위, 체감온도, 강수확률, 습도, 바람, 시간별·일별 예보다. 체감온도에는 기존 기상청 산출식 추정값을 사용한다. 일출·일몰, 자외선, 대기질, 특보는 위젯에서 사용할 공유 자료가 필요한 항목이다.

**검증.** iPhone 18 Pro 시뮬레이터에서 앱·위젯 회귀 테스트 43개와 격리된 픽스처 UI 테스트 2건이 통과했다. 키 미등록·공유 캐시·오프라인·지역명·단위와 지역별 지표 URL을 자동 검증했다. 임시 호스트에서 세 accessory 형태를 렌더링하고 기존 상세 화면을 열어 둔 경우와 앱 종료 후의 URL 진입을 확인했다. 서명 없는 기기용 Release 통합 빌드도 성공했다. UI 결과는 `/tmp/yeongdu-lock-widget-final.xcresult`에 있다.

실기기 연결은 사용할 수 없는 상태였다. 실제 잠금 화면 갤러리 등록, 위젯 추가·삭제·복수 배치, 잠금 중 공유 캐시·시스템 마스킹, Always-On, VoiceOver와 실데이터 표시·갱신 시각은 미검증이다. 다음 단계에서 잠금 화면 사용자화의 위젯 추가 메뉴에서 **잠금 화면 날씨**를 선택해 확인한다. [Apple 위젯 추가·편집 안내](https://support.apple.com/en-us/118610)

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## 10일 예보 기온 막대 간격

- `DailyForecastCardView.swift`의 일반 예보 행에서 최고기온을 막대 쪽으로 정렬했다. 최저기온의 오른쪽과 최고기온의 왼쪽이 각각 막대에서 9pt 떨어진다. 34pt 최고기온 열과 행별 막대 비교 기준은 기존 배치를 사용한다.
- iPhone 18 Pro 시뮬레이터용 앱·위젯 Debug 통합 빌드에 성공했다. 화면 렌더링은 미확인이다.

## 10단계 예보 날짜 경계와 현재 위치 지역명

2026-11-30 (KST). `KMAWeatherNormalizer.swift`에서 단기 슬롯 한 건을 버리던 규칙을 미래 날짜의 자정 단일 슬롯으로 좁혔다. 당일 단기 대표 상태가 빠졌으면 같은 KST 날짜의 초단기예보·실황을 사용한다. 공식 최고·최저 기온이 없으면 기존 결측 표시를 유지한다. `WeatherSnapshot.swift`의 최신성 판단은 오늘부터 9일 후 사이의 실제 일별 예보를 날짜순으로 중복 제거한다. `DailyForecastCardView.swift`는 오늘의 관측 기온 점을 범위 양끝 자료가 없는 경우에도 표시한다.

- `ForecastDetailData.swift`의 공통 날짜 모델에서 시간별 자료와 관측을 `[00:00, 다음 날 00:00)`로 제한한다. 미래 날짜의 자정 한 건은 일별·반일 상세로 이어진다. `ForecastDetailChart.swift`는 24:00을 플롯 경계로 사용하고 플롯을 클리핑하며 경계 밖 터치와 드래그를 무시한다.
- `CoreLocationWeatherProvider.swift`와 `SavedLocationsStore.swift`는 기존 역지오코딩의 행정구역 이름을 보존한다. `WeatherSettingsView.swift`에서 읍·면·동, 시·군, 전체를 선택하면 대시보드와 현재 위치 위젯에서 공유 `WeatherPreferences`를 사용한다. 미선택 상태와 기존 저장 파일은 기존 지역명을 유지한다. 같은 격자의 역지오코딩 실패에서 정상 이름을 유지하며, 설정 변경은 위치·기상청 조회 없이 위젯 리로드만 요청한다.
- 관련 테스트는 `WeatherNormalizationAndMergeTests.swift`, `LocationsAndDashboardViewModelTests.swift`, `WeatherWidgetTests.swift`에 있다. 다음 범위는 실제 기상청 회차와 실기기 역지오코딩 및 WidgetKit의 표시 시점 검증이다.

**검증.** iPhone 18 Pro(iOS 27.0) 회귀 테스트 43개와 서명 없는 Release 앱·위젯 빌드가 통과했다. 격리 픽스처 UI 테스트 2건에서 오늘 상세 진입, 차트 터치·드래그, 날짜 전환, 지역명 세 옵션의 미리보기·선택·재실행 후 유지를 확인했다. UI 결과는 `/tmp/yeongdu-weather-boundary-ui.xcresult`에 있다. 실제 기상청 응답, 실기기 역지오코딩과 WidgetKit의 홈 화면 표시는 미검증이다.

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## 9단계 공통 기상 정보 카드와 상세

2026-11-30 (KST). 메인 요약, 시간별 카드의 제목·시각, 일별 예보 행과 개별 기상 카드에서 기존 대형 시트를 연다. 지역과 KST 날짜를 전달하며 시트 안에서 지표를 전환해도 날짜가 유지된다. 눈·파고·낙뢰 카드는 표시된 예보의 날짜로 연다. 일출·일몰은 현재 자료 미제공 상세로 연결한다.

- `WeatherDashboardView.swift`의 `openDetail`, `HourlyForecastStripView.swift`와 `WeatherMetricsGridView.swift`가 진입점이다. `WeatherCardAndBackdrop.swift`는 가로 스크롤을 유지하며 제목에서 상세로 이동할 수 있는 선택적 버튼을 제공한다.
- `ForecastDetailData.swift`의 `ForecastDetailTopic`, `ForecastDetailMetric`, `WeatherMetricAvailability`가 상세 종류·단위·설명·시각화와 자료 가용성을 연결한다. `ForecastDetailView.swift`의 공통 시트에 지표별 요약, 바람 방위판, 수치·정성 강수 표현, 중기 일별 기온 범위·반일 확률, 전망 전문을 추가했다. `ForecastDetailChart.swift`는 기존 시간축과 선택 인터랙션을 재사용하며 관측·예보·체감온도 계산과 결측을 구분한다. 바람 상세의 SwiftUI Preview는 Debug 빌드에 포함된다.
- 일반 상세는 표시 중인 스냅샷으로 구성하므로 날짜·지표 전환에서 네트워크 요청이 없다. `WeatherSettingsView.swift`의 `KMAWarningsContent`와 `KMAWarningsState`는 기존 선택적 API를 재사용한다. 시트에서 처음 해당 항목을 열 때 전국 통보문을 조회하고 시트 세션 동안 결과를 보존한다. 자료 갱신은 당겨서 새로고침으로 요청할 수 있다.
- 출처, 단위, 발표 주기, 제공 해상도, 미지원 항목과 추가 데이터 후보는 [WEATHER_METRICS.md](WEATHER_METRICS.md)에 있다. 다음 단계에서 실제 API와 접근성을 검증하고 필요 시 관측 이력, 지역별 발효 특보, 천문·대기질 자료 또는 카드 개인화 범위를 별도 진행한다.

**검증.** iPhone 18 Pro(iOS 27.0) 회귀 테스트 41개와 서명 없는 기기용 Release 앱·위젯 빌드가 통과했다. 격리 픽스처 UI 테스트 4건에서 일별·시간별 진입, 시간별 가로 스크롤, 차트 탭·드래그, 날짜·지표 전환, 중기 일별 표시, 카드 11종 진입을 확인했다. UI 검증 중 세로 스크롤 좌표를 수정했고 신적설·파고가 들어 있는 픽스처는 별도 캐시로 실행했다. 바람·강수확률·중기 화면을 캡처에서 확인했다.

이번 검증의 실제 기상청 응답, 전국 특보 조회 실패 복구, 실기기 위젯 표출, VoiceOver 음성, 확대 글꼴과 다크 모드는 미검증이다. UI 결과는 `/tmp/yeongdu-weather-metrics-ui.xcresult`의 통과한 3건과 `/tmp/yeongdu-weather-metrics-ui-isolated.xcresult`의 카드 검증 1건에 있다.

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## 8단계 날짜별 상세 날씨

2026-11-30 (KST). 메인 일별 예보 행은 지역명, 선택 날짜와 현재 `WeatherLoadResult`를 네이티브 대형 시트에 전달한다. 상세 내부에서 날짜·지표·선택 시각을 바꾸며 조회 화면의 스크롤과 지역을 유지한다.

- `DailyForecastCardView.swift`와 `WeatherDashboardView.swift`의 `WeatherWeatherContentStack`이 진입점이다. `ForecastDetailData.swift`는 기존 스냅샷을 KST 날짜별로 그룹화한다. 날짜 전환은 로컬 선택이므로 추가 요청·응답 경합이나 키 변경이 없다.
- `ForecastDetailView.swift`는 날짜 선택과 자동 스크롤, 관측/예보 요약, 기상 상태·기온·강수·바람·습도 및 데이터가 있는 적설·파고 메뉴를 제공한다. 시간별 데이터가 없는 중기 날짜에는 일별·반일 자료를 사용한다.
- `ForecastDetailChart.swift`는 Swift Charts로 날짜 전체의 시간축, 우측 값 축, 결과가 있는 시각 선택, 기온 극값, 현재 시각, 결측 음영을 표현한다. 실제 관측점과 예보점은 모양을 다르게 하고 지나간 예보는 옅은 점선으로 나타낸다. 시간 간격이 한 시간보다 길거나 출처가 달라지면 선을 끊는다. 체감온도는 기존 결과와 산출식 출처를 사용하며, 강수 범위·미만·정성 값은 별도 목록에 표기한다. [Swift Charts](https://developer.apple.com/documentation/charts), [Apple 차트 가이드라인](https://developer.apple.com/design/human-interface-guidelines/charts)
- 관측 이력은 스냅샷의 보존 관측점 범위다. 향후 ASOS는 정해진 관측 지점의 시간 자료, AWS는 지점별 분·시간 자료를 제공한다. 새 연동 시 별도 활용신청, 관측 지점의 거리·위치 변경 이력, 자료 제공 지연과 품질·결측 처리가 필요하다. [ASOS 공공데이터포털](https://www.data.go.kr/data/15139432/openapi.do), [AWS 공공데이터포털](https://www.data.go.kr/data/15139433/openapi.do)

- 체감온도 기존 산출 정책은 여름 기온·상대습도, 겨울 기온·풍속을 사용한다. 겨울은 기온 10°C 이하와 풍속 1.3m/s 이상에서 산출한다. 이번 변경은 계산기와 API 호출 경로를 직접 수정하지 않았다. [기상청 체감온도 산출 기준](https://data.kma.go.kr/climate/windChill/selectWindChillChart.do)

**검증.** iPhone 18 Pro (iOS 27.0) 회귀 테스트 40개 통과. 최종 KST 보정 뒤 관련 정규화·상세 테스트 4개 재실행 통과. 서명 없는 기기용 Release 앱·위젯 통합 빌드 성공. 임시 픽스처 UI 테스트 2건에서 메인 일별 행 진입·닫기, 스크롤 위치 복원, 오늘과 미래 날짜, 날짜 변경 중 시트 유지, 차트 탭·드래그, 체감온도, 강수 메뉴 및 일별 전용 중기를 확인했다. 테스트가 화면 밖 날짜의 hittability를 조회하지 못해 중기 날짜의 고정 시트 검증으로 전환했다. 실제 API·실기기·VoiceOver 및 확대 글꼴의 동작은 미검증이다.

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

임시 UI 테스트 결과는 `/tmp/yeongdu-forecast-detail-verified.xcresult`에 있다. 다음 범위는 실제 데이터로 상세 화면과 접근성을 확인하는 것이다.

## 7단계 기상청 직접 연결과 개인 키 관리

2026-11-30 (KST). 실제 앱은 공공데이터포털에 HTTPS로 직접 연결한다. 키 미등록 상태는 초기 설정을 표시하며, 단기예보 연결을 성공한 후보 키만 저장한다. 중기·특보는 선택 서비스다. Mock은 프리뷰와 테스트 전용이며 이전 Mock 캐시를 실데이터로 읽거나 병합하지 않는다.

- `YeongduWeatherApp.swift`와 `WeatherSettingsView.swift`에서 초기 설정, 기존 설정의 키 관리, API별 검증 상태·시각 및 전국 기상특보 발표 목록을 제공한다. 삭제 확인 뒤 초기 설정으로 전환한다.
- `KMAAuthAndRedaction.swift`의 앱 전용 Keychain 항목은 최초 잠금 해제 후 해당 기기에서만 접근 가능하며 동기화하지 않는다. `KMAWeatherGatewayEngine.swift`는 비영구 전송, 후보 키 검사 및 전국 특보 발표 목록 요청을 구현한다. 위젯은 `WeatherWidgetTimelineAssembler`에서 App Group의 등록 여부와 실제 스냅샷만 읽는다. 키 변경·삭제 후 위젯 리로드를 요청한다.
- 실황·초단기·단기는 기존 KST 회차와 배포 여유 시간을 사용한다. 중기는 11월 27일부터 18시 회차만 조회하며 최근 24시간 범위를 넘는 재요청을 건너뛴다. 포털의 개발계정 신청 가능 트래픽은 세 서비스 각각 10,000이다. 계정 승인 한도와 실제 배포 지연은 라이브 응답으로 확인해야 한다. [단기예보](https://www.data.go.kr/data/15084084/openapi.do), [중기예보](https://www.data.go.kr/data/15059468/openapi.do), [기상특보](https://www.data.go.kr/data/15000415/openapi.do?lang=ko)
- 시뮬레이터의 로컬 서명된 앱에서 키 미등록 초기 설정 화면을 확인했다. 회귀 테스트 38개와 서명 없는 기기용 Release 통합 빌드가 통과했다. 독립 저장소를 쓴 앱 호스트 테스트에서 Keychain 등록·재조회·잘못된 후보 거부·교체·삭제를 확인했다. 호스트 없는 테스트는 Keychain 접근 권한이 없어 앱 호스트로 검증했다.
- 다음 검증 범위는 사용자 키를 넣어 실제 응답과 API별 활용신청 상태를 확인하는 것이다. 실기기 서명, 홈·잠금 화면 위젯과 백그라운드 OS 스케줄링은 미검증이다. 특보는 전국 발표 목록이며 지역별 발효 판정은 미구현이다. 상세 디지털 중기 격자 데이터는 현재 개인 키 경로의 광역 중기 서비스와 별도다.

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

### 초기 설정 화면 보정

- `KMASetupView`에서 키 입력과 표시 버튼을 한 행에 모았다. 주요 버튼 하나가 연결 테스트, 진행 중, 저장 단계에 맞춰 바뀐다. 최초 실행에서는 검사 결과가 나온 뒤 API별 상태를 보여주고, 발급·활용신청 안내는 펼쳐서 볼 수 있다. [Apple 온보딩](https://developer.apple.com/design/human-interface-guidelines/onboarding), [Apple 버튼](https://developer.apple.com/design/human-interface-guidelines/buttons)
- iPhone 18 Pro 로컬 서명 Debug 통합 빌드와 미등록 첫 화면 캡처를 확인했다. 이 변경 후 실제 키로 연결·저장하는 동작과 실기기 표시는 미검증이다.

### 인증키 입력 행 높이와 붙여넣기

- `KMASetupView`의 입력을 한 줄로 줄이고, 시스템 붙여넣기 버튼을 입력 카드 바깥의 섹션 푸터 오른쪽으로 이동했다.
- iPhone 18 Pro 로컬 서명 Debug 통합 빌드 및 최초 실행 레이아웃 캡처를 확인했다. 실제 키 붙여넣기는 미검증이다.

## 6단계 디자인 개선

2026-11-27 (KST). 저장소의 Xcode 27.2, Swift 6, iOS 17.0 최소 배포 버전을 사용한다. 앱과 위젯은 기존 기상청 게이트웨이, 스냅샷, App Group, 지역·단위 설정과 App Intents 구조를 공유한다. Codex와 Antigravity는 루트의 [AGENTS.md](AGENTS.md)를 작업 규칙으로 읽는다. [Google Antigravity 규칙](https://antigravity.google/docs/rules/)

### 6.1 공통 디자인과 메인 화면

- iPhone 18 Pro의 변경 전 Mock 화면에서는 작은 지역명, 82pt 기온, 일정한 카드 헤더와 테두리, 파란색 그라디언트 위의 큰 단일 광원이 확인됐다. 첨부 참조에서는 현재 기온과 지역명이 더 크고, 요약과 예보 사이 여백이 넓으며, 예보 칸 사이 간격이 좁다.
- `DesignSystem/WeatherTheme.swift`와 `WeatherCardAndBackdrop.swift`에서 카드 반경과 간격, 재질 위 색과 대비를 조정했다. `WeatherHeroHeaderView`는 얇은 96pt 기본 기온과 큰 지역명, `HourlyForecastStripView`는 촘촘한 지연 로딩 열을 사용한다. `SavedLocationCardRow`는 SwiftUI 목록 안에서 지역명과 기온의 크기 차이를 키운다.
- iPhone 18 Pro (iOS 27.0)용 Debug 앱·위젯 통합 빌드 성공. 다음 작업은 상세 카드와 스크롤 전환이다.

### 6.2 상세 카드와 스크롤

- `WeatherDashboardView.swift`는 요약 헤더가 화면 위쪽을 벗어날 때만 축약 헤더 표시 상태를 바꾼다. 세로·가로 스크롤, 당겨서 새로고침과 지역 선택은 SwiftUI 기본 동작을 사용한다. 하단 위치·목록 버튼과 페이지 표시기에 공개 Liquid Glass 및 iOS 17 소재 대체를 적용했다.
- `DailyForecastCardView.swift`에서 일별 온도와 구분선을 정렬하고 범위·현재 점이 막대 안에 들어오도록 했다. `WeatherMetricsGridView.swift`는 바람·습도와 강수 지표를 묶고 기존 풍향을 작은 방위판으로 표시한다.
- iPhone 18 Pro용 Debug 앱·위젯 통합 빌드 성공. 다음 작업은 홈·잠금 화면 위젯이다.

### 6.3 위젯

- `YeongduWeatherWidget/Views/HomeScreenWeatherWidgetViews.swift`는 Small 기온, Medium 시간별 예보, Large 시간별·일별 범위의 공간 배분을 각각 다듬었다. 시스템 여백과 `.containerBackground(for: .widget)`를 유지한다. 전체 색상 모드는 날씨 팔레트, 틴트 모드는 시스템 배경과 단색 심볼을 사용한다.
- `LockScreenWeatherWidgetViews.swift`는 Inline 길이에 맞춰 내용을 줄이고, Circular 게이지·Rectangular 요약의 기온 계층과 접근성 라벨을 개선했다. 타임라인, 지역 설정, 공유 저장소 및 딥 링크 계약은 기존 경로를 사용한다.
- iPhone 18 Pro용 Debug 앱·위젯 통합 빌드 성공. 홈·잠금 화면의 실표출과 시스템 틴트는 미검증이다. 다음 작업은 자체 날씨 배경 및 모션이다.

### 6.4 날씨 장면

- `DesignSystem/WeatherBackdrop.swift`의 `WeatherBackdrop`은 현재 KST를 1분 단위로 평가한다. `WeatherTwilight`는 06:00과 18:30 전후의 조명과 색을 보간한다. 정확한 출몰 시각과 안개 상태는 제공하지 않는다. 흐림·강수 장면의 낮은 안개층은 자체 배경 장식이다.
- `WeatherAtmosphereView`는 맑은 날의 광원, 야간의 별, 구름층, 비·눈을 공개 Canvas로 그린다. 구름은 최대 초당 12회, 강수 장식은 최대 초당 24회 갱신한다. 시드 배열을 재사용한다. 비활성화, 화면 가림, 저전력 모드, 동작 줄이기에서는 정적 장면으로 전환한다. 투명도 줄이기는 가독성 중심의 그라디언트를 표시한다.
- 최종 화면 확인에서 `WeatherDashboardView`의 축약 헤더 아래에 페이드를 추가했다. 중기전망 전문은 상세 영역의 기존 카드에 표시한다. `WeatherTheme.swift`의 공통 팔레트는 앱과 위젯이 함께 사용하며, 위젯은 정적으로 렌더링한다.

## 최종 검증

- Xcode 27.2에서 iPhone 18 Pro (iOS 27.0) Debug 앱·위젯 통합 빌드와 서명 없는 iOS Release 앱·위젯 빌드가 성공했다.
- 기존 Swift Testing 7개 스위트, 34개 통과. 기상청 파싱·결측·회차 경계·정규화, 캐시, 환경 설정, 위치, 타임라인 구성, 위젯 리로드 호출, 딥 링크를 포함한다.
- 시뮬레이터 GUI 대신 임시 XCTest 2건을 실행했다. 시간별 가로 스크롤, 축약 헤더, 상세 카드, 지역 시트 열기·닫기를 캡처에서 확인했다. 첫 UI 시도는 세 번 스크롤한 뒤 화면 밖의 습도 텍스트를 검사해 실패했다. 두 번 스크롤한 뒤 상세 영역을 캡처하는 방식으로 바꿨다.
- 앱과 위젯 픽스처 캡처를 첨부 참조와 비교했다. 확대된 얇은 현재 기온, 전망문이 빠진 시간별 카드, 스크롤 중 헤더와 정렬된 기온 범위가 화면에서 확인됐다. 위젯은 앱에 임시로 호스팅한 6종의 정적 레이아웃에서 확인했다. Small 기온, Medium의 6개 시간 열, Large의 5일 막대가 같은 캡처에 들어갔다.
- 로컬 결과는 `/tmp/yeongdu-weather-design-regression.xcresult`와 `/tmp/yeongdu-weather-ui-final.xcresult`에 있다. 임시 UI 검증 타깃은 저장소에 추가하지 않았다.

## 남은 검증과 다음 범위

- 시뮬레이터 빌드 및 테스트는 아래 명령을 사용한다. 이 항목은 6단계 당시의 디자인 검증 기록이다. 현행 실행 경로는 위 7단계를 따른다.
- 다음 단계는 서명된 실기기에서 홈·잠금 화면 위젯 6종, App Group, 위젯 리로드·배경 갱신, 틴트·투명 모드, VoiceOver와 큰 글자 및 iOS 17의 소재 대체를 확인하는 범위다.
- 구름·비·눈·KST 전환의 움직임, 저전력·동작 줄이기에서의 전환, 프레임 시간·에너지 사용량은 실기기 미검증이다. 실제 일출·일몰, 기상특보 및 안개 관측은 현재 데이터 계약에 없다.

```sh
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme YeongduWeather -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.0' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
xcodebuild -scheme YeongduWeather -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

### 6.5 메인 10일 예보 간격

- `DailyForecastCardView.swift`의 일반 예보 행에서 최고기온 열을 42pt에서 34pt로 줄이고 왼쪽으로 정렬했다. 막대가 8pt 늘어나며 양옆 기온과 막대의 간격은 9pt로 맞췄다.
- 위 시뮬레이터 Debug 통합 빌드 성공. 변경 후 화면 캡처는 미검증이다. 다음 검증 범위는 위와 같다.

### 6.6 스크롤 요약과 예보 틴트

- `WeatherDashboardView.swift`의 축약 헤더를 하늘 위에 배치했다. 현재 위치에서는 위치 아이콘을 표시하고, 현재 기온 옆에는 체감온도 또는 날씨 상태를 표시한다. 체감온도의 추정 표기를 유지한다. 헤더 높이에 맞춰 뒤쪽 예보 콘텐츠가 서서히 드러난다.
- `WeatherCardAndBackdrop.swift`는 메인 날씨 콘텐츠의 조건에 따라 맑음은 파란색, 흐림·눈은 회청색, 강수 등은 짙은 청회색으로 틴트를 적용한다. 시간별·일별 강수확률은 청록색을 더 선명하게 조정했다.
- iPhone 18 Pro Debug 통합 빌드 성공. 실기기에서의 색상과 반투명 합성은 미검증이다.
- 임시 스크롤 UI 테스트 1건이 통과했다. 시뮬레이터 캡처에서 현재·체감 기온과 파란 카드 틴트를 확인했다. 캡처에서 발견한 겹침은 헤더 영역 전체를 가린 뒤 18pt에 걸쳐 예보를 드러내도록 수정했다. 최종 보정은 통합 빌드로 확인했다. 다음 검증 범위는 위와 같다.

### 6.7 최고기온 정렬

- `DailyForecastCardView.swift`에서 최고기온을 34pt 열의 오른쪽에 정렬했다. 막대 폭은 유지했다. 시뮬레이터 Debug 통합 빌드 성공. 변경 후 화면은 미확인이다.

### 6.8 현재 기온 굵기

- `WeatherHeroHeaderView`와 홈 위젯 Small·Medium·Large의 공용 `WidgetCurrentTemperature`를 Medium으로 조정했다.
- 시뮬레이터 Debug 앱·위젯 통합 빌드 성공. 변경 후 화면은 미확인이다.

### 6.9 메인 카드 배경 블러

- `WeatherDashboardView`의 메인 페이지만 공용 카드에 얇은 시스템 배경 블러와 낮은 불투명도의 날씨 틴트를 적용한다. 시스템 투명도 줄이기에서는 단색 배경을 사용한다.
- iPhone 18 Pro Debug 통합 빌드 성공. Mock 야간 화면에서 시간별·일별 카드의 배경과 전경 대비를 캡처로 확인했다. 실기기 효과는 미검증이다.

### 6.10 현재 기온 굵기 보정

- `WeatherHeroHeaderView`와 홈 위젯의 `WidgetCurrentTemperature`에서 현재 기온 굵기를 Medium에서 Regular로 낮췄다.
- 시뮬레이터 Debug 앱·위젯 통합 빌드 성공. 변경 후 화면은 미확인이다.

### 6.11 메인 화면 하단

- `WeatherDashboardView.swift`에서 화면 전체에 날씨 배경을 깔고 스크롤 하단 24pt에 페이드를 적용했다. 뒤쪽 배경이 하단까지 이어지며 마지막 카드용 여백에 기기 하단 안전 영역을 반영한다.
- iPhone 18 Pro Debug 통합 빌드 및 Mock 초기 화면 캡처 확인. 실기기와 목록 끝까지의 스크롤은 미확인이다.

### 6.12 대형 위젯 일별 예보

- `WeatherWidgetTimelineAssembler`는 각 엔트리의 KST 날짜 이후 예보에서 최대 5일을 전달한다. `WeatherWidgetEntry`의 미리보기도 내일부터 시작한다. `LargeWeatherWidgetView`는 오늘 행과 현재 기온 점이 빠진 일별 목록을 표시한다.
- iPhone 18 Pro 통합 빌드 및 `xcodebuild test -only-testing:YeongduWeatherTests/WeatherWidgetTests` 통과. 위젯 관련 6건을 실행했고, 날짜 5개의 순서를 검증했다. 홈 화면 실표출은 미확인이다.

### 6.13 시간대별 배경 방향

- `WeatherBackdrop.swift`의 하늘·새벽/저녁·주간 광원, `SavedLocationCardRow`와 `WidgetAtmosphericBackground`의 배경을 위에서 아래로 흐르는 그라데이션으로 바꿨다. 위젯 틴트 모드는 시스템 배경을 사용한다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. 시간대별 화면과 홈 화면 위젯 실표출은 미확인이다.

### 6.14 현재 기온 크기와 굵기

- `WeatherHeroHeaderView`의 현재 기온을 Light 100pt로 조정했다. 홈 위젯의 `WidgetCurrentTemperature`는 Light이며 Small·Large 49pt, Medium 36pt다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. 변경 후 화면은 미확인이다.

### 6.15 참조 이미지 기반 현재 기온 서체

- `WeatherHeroHeaderView`와 홈 위젯의 `WidgetCurrentTemperature`에 iOS 기본 서체의 Thin 굵기를 적용하고 자간 보정을 글자 크기의 −3.5%에서 −2%로 완화했다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. 변경 후 화면은 미확인이다.

### 6.16 홈 위젯 서체 조정

- `HomeScreenWeatherWidgetViews.swift`에서 첨부 사진을 참고해 현재 기온에 iOS 기본 서체 Light를 적용했다. 소형·대형은 44pt, 중형은 기존 공간에 맞춰 36pt다. 지역명은 14pt Semibold, 대형의 시간 라벨은 11pt Semibold, 일별 기온은 13pt로 맞췄다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. 홈 화면에서 참조 이미지와의 시각 비교는 미확인이다.

### 6.17 하단 콘텐츠 가시성

- `WeatherDashboardView.swift`에서 스크롤 하단 24pt 페이드를 제거해 콘텐츠가 뷰포트 끝까지 표시되게 했다. 축약 헤더의 상단 페이드와 마지막 카드용 하단 여백을 유지했다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. 변경 후 화면은 미확인이다.

### 6.18 홈 인디케이터 영역까지 예보 표시

- `WeatherDashboardView.swift`에서 하단 안전 영역을 포함한 뷰포트의 높이를 지역 페이지에 적용했다. 하단 버튼은 안전 영역 위에 고정하고 스크롤 콘텐츠의 마지막 여백을 유지했다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. Mock 대시보드의 10일 예보 행이 화면 하단까지 그려지는 것을 캡처로 확인했다. 마지막 정보까지 스크롤하는 동작과 실기기는 미확인이다.

### 6.19 위젯 강수확률 숨김

- `HomeScreenWeatherWidgetViews.swift`의 시간별·일별 강수확률과 시간별 VoiceOver 확률 문구를 제거했다. `WeatherWidgetTimelineAssembler`의 홈·잠금 화면 위젯 공용 요약은 관측 강수량만 전달한다. 위젯 미리보기에서도 확률 문구를 제거했다.
- iPhone 18 Pro 통합 빌드 및 위젯 테스트 6건 통과. 홈·잠금 화면 실표시는 미확인이다.

### 6.20 대형 위젯 일별 아이콘 정렬

- `WidgetDailyForecastRows`에서 아이콘 중심을 요일 열 끝과 기온 막대 시작 사이의 중간보다 막대 쪽으로 3pt 이동했다. 요일·기온 열과 막대 폭은 유지했다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. 홈 화면 실표시는 미확인이다.

### 6.21 대형 위젯 일별 예보 간격

- `WidgetDailyForecastRows`의 요일 열과 아이콘 열을 좁혀 아이콘과 최저기온을 요일 쪽으로 이동했다. 확보된 폭은 기온 막대에 사용한다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. 홈 화면 실표시는 미확인이다.

### 6.22 스크롤 축약 헤더 잘림 보정

- `WeatherDashboardView.swift`에서 대시보드의 상단 안전 영역과 지역 페이지의 시작 위치 차이를 축약 헤더의 상단 여백에 반영했다. 상단 페이드의 높이에도 같은 여백을 포함한다.
- iPhone 18 Pro Debug 앱·위젯 통합 빌드 성공. 현재 위치에서 스크롤한 후의 화면은 미확인이다.
